// REST API service for ClimateDesk
import ballerina/http;
import ballerina/log;
import ballerina/time;
import ballerina/uuid;

// CORS configuration
@http:ServiceConfig {
    cors: {
        allowOrigins: ["*"], // Configure based on environment
        allowCredentials: false,
        allowHeaders: ["CORELATION_ID", "Authorization", "Content-Type"],
        allowMethods: ["GET", "POST", "PUT", "DELETE", "OPTIONS"]
    }
}
service /v1 on new http:Listener(getConfig().server.port) {
    
    // Health check endpoint
    resource function get health() returns http:Ok|http:InternalServerError {
        if checkDatabaseHealth() {
            return http:OK;
        } else {
            return http:INTERNAL_SERVER_ERROR;
        }
    }
    
    // List areas with pagination
    resource function get areas(
        http:RequestContext ctx,
        int 'limit = 20,
        int offset = 0
    ) returns AreaResponse|http:BadRequest|http:InternalServerError {
        
        if 'limit > 100 {
            return http:BAD_REQUEST;
        }
        
        Area[]|error areas = getAllAreas('limit, offset);
        if areas is error {
            log:printError("Failed to get areas", areas);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        int|error totalCount = getAreaCount();
        if totalCount is error {
            log:printError("Failed to get area count", totalCount);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        return {
            areas: areas,
            pagination: {
                'limit: 'limit,
                offset: offset,
                total: totalCount
            }
        };
    }
    
    // Get specific area
    resource function get areas/[string areaId](http:RequestContext ctx) returns Area|http:NotFound|http:InternalServerError {
        Area|error? area = getAreaById(areaId);
        if area is error {
            log:printError(string `Failed to get area ${areaId}`, area);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        if area is () {
            return http:NOT_FOUND;
        }
        
        return area;
    }
    
    // List alerts with filtering and pagination
    resource function get alerts(
        http:RequestContext ctx,
        string? area_id = (),
        string? since = (),
        string? level = (),
        string? 'type = (),
        int 'limit = 20,
        int offset = 0,
        string lang = "en"
    ) returns AlertResponse|http:BadRequest|http:InternalServerError {
        
        if 'limit > 100 {
            return http:BAD_REQUEST;
        }
        
        // Parse optional parameters
        time:Utc? sinceTime = ();
        if since is string {
            sinceTime = time:utcFromString(since);
            if sinceTime is error {
                return http:BAD_REQUEST;
            }
        }
        
        AlertLevel? alertLevel = ();
        if level is string {
            alertLevel = AlertLevel.fromString(level);
            if alertLevel is error {
                return http:BAD_REQUEST;
            }
        }
        
        AlertType? alertType = ();
        if 'type is string {
            alertType = AlertType.fromString('type);
            if alertType is error {
                return http:BAD_REQUEST;
            }
        }
        
        AlertQueryParams params = {
            areaId: area_id,
            since: sinceTime,
            level: alertLevel,
            alertType: alertType,
            'limit: 'limit,
            offset: offset
        };
        
        Alert[]|error alerts = getAlerts(params);
        if alerts is error {
            log:printError("Failed to get alerts", alerts);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        int|error totalCount = getAlertCount(params);
        if totalCount is error {
            log:printError("Failed to get alert count", totalCount);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        return {
            alerts: alerts,
            pagination: {
                'limit: 'limit,
                offset: offset,
                total: totalCount
            }
        };
    }
    
    // Get specific alert
    resource function get alerts/[string alertId](
        http:RequestContext ctx,
        string lang = "en"
    ) returns Alert|http:NotFound|http:InternalServerError {
        Alert|error? alert = getAlertById(alertId);
        if alert is error {
            log:printError(string `Failed to get alert ${alertId}`, alert);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        if alert is () {
            return http:NOT_FOUND;
        }
        
        return alert;
    }
    
    // Get areas within radius of a point
    resource function get areas/near(
        http:RequestContext ctx,
        decimal lat,
        decimal lon,
        decimal radius_km = 10.0
    ) returns Area[]|http:BadRequest|http:InternalServerError {
        
        if lat < -90 || lat > 90 || lon < -180 || lon > 180 {
            return http:BAD_REQUEST;
        }
        
        if radius_km <= 0 || radius_km > 100 {
            return http:BAD_REQUEST;
        }
        
        Area[]|error allAreas = getAllAreas(1000, 0); // Get all areas for distance calculation
        if allAreas is error {
            log:printError("Failed to get areas for proximity search", allAreas);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        Area[] nearbyAreas = [];
        foreach Area area in allAreas {
            decimal distance = calculateDistance(lat, lon, area.centerLat, area.centerLon);
            if distance <= radius_km {
                nearbyAreas.push(area);
            }
        }
        
        return nearbyAreas;
    }
    
    // Get active alerts near a point
    resource function get alerts/near(
        http:RequestContext ctx,
        decimal lat,
        decimal lon,
        decimal radius_km = 10.0,
        string lang = "en"
    ) returns Alert[]|http:BadRequest|http:InternalServerError {
        
        if lat < -90 || lat > 90 || lon < -180 || lon > 180 {
            return http:BAD_REQUEST;
        }
        
        if radius_km <= 0 || radius_km > 100 {
            return http:BAD_REQUEST;
        }
        
        // Get nearby areas first
        Area[]|http:BadRequest|http:InternalServerError nearbyAreas = areas/near(ctx, lat, lon, radius_km);
        if nearbyAreas is http:BadRequest || nearbyAreas is http:InternalServerError {
            return nearbyAreas;
        }
        
        Alert[] allNearbyAlerts = [];
        
        // Get alerts for each nearby area
        foreach Area area in nearbyAreas {
            AlertQueryParams params = {
                areaId: area.id,
                'limit: 100,
                offset: 0
            };
            
            Alert[]|error areaAlerts = getAlerts(params);
            if areaAlerts is error {
                log:printError(string `Failed to get alerts for area ${area.id}`, areaAlerts);
                continue;
            }
            
            // Filter for active alerts only
            foreach Alert alert in areaAlerts {
                if alert.expiresAt is () || alert.expiresAt > time:utcNow() {
                    allNearbyAlerts.push(alert);
                }
            }
        }
        
        // Sort by score descending
        allNearbyAlerts.sort(function(Alert a, Alert b) returns int {
            return b.score - a.score;
        });
        
        return allNearbyAlerts;
    }
    
    // Submit a public alert report (if enabled)
    resource function post alerts/report(
        http:RequestContext ctx,
        PublicAlertRequest payload
    ) returns http:Created|http:BadRequest|http:Forbidden|http:InternalServerError {
        
        Config config = getConfig();
        if !config.features.publicReports {
            return http:FORBIDDEN;
        }
        
        // Validate payload
        if payload.lat < -90 || payload.lat > 90 || payload.lon < -180 || payload.lon > 180 {
            return http:BAD_REQUEST;
        }
        
        if payload.description.length() < 10 {
            return http:BAD_REQUEST;
        }
        
        // Find closest area
        string? areaId = findClosestArea(payload.lat, payload.lon);
        if areaId is () {
            return http:BAD_REQUEST;
        }
        
        // Create source event
        SourceEvent event = {
            id: uuid:createType4AsString(),
            source: "public_report",
            eventType: payload.eventType,
            lat: payload.lat,
            lon: payload.lon,
            areaId: areaId,
            startedAt: time:utcNow(),
            endsAt: (),
            rawText: payload.description,
            severityHint: payload.severity,
            probability: (),
            rawData: payload.toJson(),
            processedAt: (),
            createdAt: time:utcNow()
        };
        
        error? result = insertSourceEvent(event);
        if result is error {
            log:printError("Failed to insert public report", result);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        log:printInfo(string `Public report submitted for area ${areaId}: ${payload.eventType}`);
        
        return http:CREATED;
    }
    
    // Get system statistics (admin endpoint)
    resource function get stats(http:RequestContext ctx) returns SystemStats|http:InternalServerError {
        
        // Basic authentication check (in production, use proper auth)
        Config config = getConfig();
        if !config.features.publicStats {
            return http:FORBIDDEN;
        }
        
        SystemStats|error stats = getSystemStats();
        if stats is error {
            log:printError("Failed to get system stats", stats);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        return stats;
    }
    
    // Test endpoint for notification delivery (admin only)
    resource function post test/notify(
        http:RequestContext ctx,
        TestNotificationRequest payload
    ) returns http:Ok|http:BadRequest|http:Forbidden|http:InternalServerError {
        
        Config config = getConfig();
        if !config.features.testEndpoints {
            return http:FORBIDDEN;
        }
        
        // Validate test notification request
        if payload.channel == SMS && payload.phoneNumber is () {
            return http:BAD_REQUEST;
        }
        
        if payload.channel == TELEGRAM && payload.chatId is () {
            return http:BAD_REQUEST;
        }
        
        // Create test delivery
        TestDelivery testDelivery = {
            id: uuid:createType4AsString(),
            channel: payload.channel,
            message: payload.message,
            phoneNumber: payload.phoneNumber,
            chatId: payload.chatId,
            createdAt: time:utcNow()
        };
        
        // Queue for delivery
        error? result = queueTestDelivery(testDelivery);
        if result is error {
            log:printError("Failed to queue test delivery", result);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        log:printInfo(string `Test notification queued: ${payload.channel}`);
        
        return http:OK;
    }
    
    // Lookup area by coordinates
    resource function get areas/lookup(
        http:RequestContext ctx,
        decimal lat,
        decimal lon
    ) returns Area|http:BadRequest|http:NotFound|http:InternalServerError {
        
        if lat < -90 || lat > 90 || lon < -180 || lon > 180 {
            return http:BAD_REQUEST;
        }
        
        string? areaId = findClosestArea(lat, lon);
        if areaId is () {
            return http:NOT_FOUND;
        }
        
        Area|error? area = getAreaById(areaId);
        if area is error {
            log:printError(string `Failed to get area ${areaId}`, area);
            return http:INTERNAL_SERVER_ERROR;
        }
        
        if area is () {
            return http:NOT_FOUND;
        }
        
        return area;
    }
}

// Helper function to queue test delivery
function queueTestDelivery(TestDelivery delivery) returns error? {
    // In a real implementation, this would queue the delivery for processing
    // For now, just log it
    log:printInfo(string `Test delivery queued: ${delivery.toJsonString()}`);
    return ();
}
