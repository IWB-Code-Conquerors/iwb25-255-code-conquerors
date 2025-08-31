// WebSocket streaming service for real-time alerts
import ballerina/websocket;
import ballerina/log;
import ballerina/time;
import ballerina/uuid;

// WebSocket connection registry
map<websocket:Caller> connections = {};
map<StreamSubscription> subscriptions = {};

// WebSocket service for real-time alert streaming
service /v1/stream on new websocket:Listener(getConfig().websocket.port) {
    
    resource function get .(websocket:Caller caller) returns websocket:Service {
        return new StreamService(caller);
    }
}

service class StreamService {
    private websocket:Caller caller;
    private string connectionId;
    
    function init(websocket:Caller caller) {
        self.caller = caller;
        self.connectionId = uuid:createType4AsString();
    }
    
    remote function onOpen() returns error? {
        connections[self.connectionId] = self.caller;
        log:printInfo(string `WebSocket connection opened: ${self.connectionId}`);
        
        // Send welcome message
        WelcomeMessage welcome = {
            'type: "welcome",
            connectionId: self.connectionId,
            serverTime: time:utcNow(),
            supportedTypes: ["subscribe", "unsubscribe", "ping"]
        };
        
        check self.caller->writeMessage(welcome.toJsonString());
    }
    
    remote function onMessage(websocket:Caller caller, json message) returns error? {
        log:printDebug(string `WebSocket message received: ${message.toJsonString()}`);
        
        // Parse message type
        string messageType = <string>message.'type;
        
        match messageType {
            "subscribe" => {
                check self.handleSubscribe(message);
            }
            "unsubscribe" => {
                check self.handleUnsubscribe(message);
            }
            "ping" => {
                check self.handlePing(message);
            }
            _ => {
                ErrorMessage errorMsg = {
                    'type: "error",
                    code: "UNKNOWN_MESSAGE_TYPE",
                    message: string `Unknown message type: ${messageType}`,
                    timestamp: time:utcNow()
                };
                check caller->writeMessage(errorMsg.toJsonString());
            }
        }
    }
    
    remote function onClose(websocket:Caller caller, int statusCode, string reason) {
        // Clean up connection and subscriptions
        _ = connections.remove(self.connectionId);
        _ = subscriptions.remove(self.connectionId);
        
        log:printInfo(string `WebSocket connection closed: ${self.connectionId}, status: ${statusCode}, reason: ${reason}`);
    }
    
    remote function onError(websocket:Caller caller, error err) {
        log:printError(string `WebSocket error for connection ${self.connectionId}`, err);
        
        // Clean up on error
        _ = connections.remove(self.connectionId);
        _ = subscriptions.remove(self.connectionId);
    }
    
    function handleSubscribe(json message) returns error? {
        // Parse subscription request
        SubscribeMessage subMsg = check message.fromJsonWithType(SubscribeMessage);
        
        // Validate subscription parameters
        if subMsg.areaIds.length() == 0 {
            ErrorMessage errorMsg = {
                'type: "error",
                code: "INVALID_SUBSCRIPTION",
                message: "At least one area ID is required",
                timestamp: time:utcNow()
            };
            check self.caller->writeMessage(errorMsg.toJsonString());
            return;
        }
        
        // Create subscription
        StreamSubscription subscription = {
            connectionId: self.connectionId,
            areaIds: subMsg.areaIds,
            levels: subMsg.levels ?: [ADVISORY, WATCH, WARNING],
            types: subMsg.types ?: [RAIN, FLOOD, HEAT, AQI],
            lang: subMsg.lang ?: "en",
            includeExpired: subMsg.includeExpired ?: false,
            createdAt: time:utcNow()
        };
        
        subscriptions[self.connectionId] = subscription;
        
        // Send confirmation
        SubscriptionConfirmedMessage confirmed = {
            'type: "subscription_confirmed",
            subscription: subscription,
            timestamp: time:utcNow()
        };
        
        check self.caller->writeMessage(confirmed.toJsonString());
        
        // Send current active alerts matching subscription
        check self.sendCurrentAlerts(subscription);
        
        log:printInfo(string `WebSocket subscription created for connection ${self.connectionId}: ${subMsg.areaIds.length()} areas`);
    }
    
    function handleUnsubscribe(json message) returns error? {
        _ = subscriptions.remove(self.connectionId);
        
        UnsubscribeConfirmedMessage confirmed = {
            'type: "unsubscribe_confirmed",
            timestamp: time:utcNow()
        };
        
        check self.caller->writeMessage(confirmed.toJsonString());
        
        log:printInfo(string `WebSocket subscription removed for connection ${self.connectionId}`);
    }
    
    function handlePing(json message) returns error? {
        PongMessage pong = {
            'type: "pong",
            timestamp: time:utcNow()
        };
        
        check self.caller->writeMessage(pong.toJsonString());
    }
    
    function sendCurrentAlerts(StreamSubscription subscription) returns error? {
        // Get alerts for each subscribed area
        foreach string areaId in subscription.areaIds {
            AlertQueryParams params = {
                areaId: areaId,
                'limit: 50,
                offset: 0
            };
            
            Alert[]|error alerts = getAlerts(params);
            if alerts is error {
                log:printError(string `Failed to get alerts for area ${areaId}`, alerts);
                continue;
            }
            
            // Filter and send matching alerts
            foreach Alert alert in alerts {
                if self.alertMatchesSubscription(alert, subscription) {
                    AlertMessage alertMsg = {
                        'type: "alert",
                        alert: alert,
                        timestamp: time:utcNow()
                    };
                    
                    check self.caller->writeMessage(alertMsg.toJsonString());
                }
            }
        }
    }
    
    function alertMatchesSubscription(Alert alert, StreamSubscription subscription) returns boolean {
        // Check if alert area is subscribed
        if !subscription.areaIds.includes(alert.areaId) {
            return false;
        }
        
        // Check alert level
        if !subscription.levels.includes(alert.level) {
            return false;
        }
        
        // Check alert type
        if !subscription.types.includes(alert.alertType) {
            return false;
        }
        
        // Check if expired (unless including expired alerts)
        if !subscription.includeExpired && alert.expiresAt != () && alert.expiresAt <= time:utcNow() {
            return false;
        }
        
        return true;
    }
}

// Broadcast alert to all relevant WebSocket connections
public function broadcastAlert(Alert alert) returns error? {
    if connections.length() == 0 {
        return; // No active connections
    }
    
    AlertMessage alertMsg = {
        'type: "alert",
        alert: alert,
        timestamp: time:utcNow()
    };
    
    string alertMsgJson = alertMsg.toJsonString();
    int broadcastCount = 0;
    
    // Send to all matching subscriptions
    foreach string connectionId in subscriptions.keys() {
        StreamSubscription? subscription = subscriptions[connectionId];
        if subscription is () {
            continue;
        }
        
        websocket:Caller? caller = connections[connectionId];
        if caller is () {
            // Clean up stale subscription
            _ = subscriptions.remove(connectionId);
            continue;
        }
        
        // Check if alert matches this subscription
        if alertMatchesSubscription(alert, subscription) {
            error? result = caller->writeMessage(alertMsgJson);
            if result is error {
                log:printError(string `Failed to send alert to WebSocket connection ${connectionId}`, result);
                // Clean up failed connection
                _ = connections.remove(connectionId);
                _ = subscriptions.remove(connectionId);
            } else {
                broadcastCount += 1;
            }
        }
    }
    
    if broadcastCount > 0 {
        log:printInfo(string `Alert ${alert.id} broadcasted to ${broadcastCount} WebSocket connections`);
    }
}

// Broadcast system message to all connections
public function broadcastSystemMessage(SystemMessage message) returns error? {
    if connections.length() == 0 {
        return; // No active connections
    }
    
    string messageJson = message.toJsonString();
    int broadcastCount = 0;
    
    foreach string connectionId in connections.keys() {
        websocket:Caller? caller = connections[connectionId];
        if caller is () {
            continue;
        }
        
        error? result = caller->writeMessage(messageJson);
        if result is error {
            log:printError(string `Failed to send system message to WebSocket connection ${connectionId}`, result);
            // Clean up failed connection
            _ = connections.remove(connectionId);
            _ = subscriptions.remove(connectionId);
        } else {
            broadcastCount += 1;
        }
    }
    
    if broadcastCount > 0 {
        log:printInfo(string `System message broadcasted to ${broadcastCount} WebSocket connections`);
    }
}

// Get WebSocket connection stats
public function getWebSocketStats() returns WebSocketStats {
    return {
        activeConnections: connections.length(),
        activeSubscriptions: subscriptions.length(),
        averageAreasPerSubscription: calculateAverageAreasPerSubscription()
    };
}

function calculateAverageAreasPerSubscription() returns decimal {
    if subscriptions.length() == 0 {
        return 0.0;
    }
    
    int totalAreas = 0;
    foreach StreamSubscription subscription in subscriptions {
        totalAreas += subscription.areaIds.length();
    }
    
    return <decimal>totalAreas / <decimal>subscriptions.length();
}

function alertMatchesSubscription(Alert alert, StreamSubscription subscription) returns boolean {
    // Check if alert area is subscribed
    if !subscription.areaIds.includes(alert.areaId) {
        return false;
    }
    
    // Check alert level
    if !subscription.levels.includes(alert.level) {
        return false;
    }
    
    // Check alert type
    if !subscription.types.includes(alert.alertType) {
        return false;
    }
    
    // Check if expired (unless including expired alerts)
    if !subscription.includeExpired && alert.expiresAt != () && alert.expiresAt <= time:utcNow() {
        return false;
    }
    
    return true;
}

// Cleanup inactive connections periodically
public function cleanupInactiveConnections() returns error? {
    string[] connectionsToRemove = [];
    
    foreach string connectionId in connections.keys() {
        websocket:Caller? caller = connections[connectionId];
        if caller is () {
            connectionsToRemove.push(connectionId);
            continue;
        }
        
        // Try to ping the connection
        PingMessage ping = {
            'type: "ping",
            timestamp: time:utcNow()
        };
        
        error? result = caller->writeMessage(ping.toJsonString());
        if result is error {
            log:printDebug(string `Connection ${connectionId} appears inactive, marking for removal`);
            connectionsToRemove.push(connectionId);
        }
    }
    
    // Remove inactive connections
    foreach string connectionId in connectionsToRemove {
        _ = connections.remove(connectionId);
        _ = subscriptions.remove(connectionId);
    }
    
    if connectionsToRemove.length() > 0 {
        log:printInfo(string `Cleaned up ${connectionsToRemove.length()} inactive WebSocket connections`);
    }
}
