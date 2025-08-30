// Telegram Bot notification delivery
import ballerina/http;
import ballerina/log;
import ballerina/time;

// Telegram Bot API client
http:Client? telegramClient = ();
string? botToken = ();

// Initialize Telegram service
public function initTelegramService() returns error? {
    Config config = getConfig();
    
    if !config.features.telegramNotifications {
        log:printInfo("Telegram notifications disabled by configuration");
        return;
    }
    
    if config.telegram.botToken.length() == 0 {
        log:printWarn("Telegram bot token not configured");
        return;
    }
    
    botToken = config.telegram.botToken;
    
    // Initialize Telegram Bot API client
    telegramClient = check new(
        url = "https://api.telegram.org"
    );
    
    // Test bot connectivity
    error? testResult = testBotConnection();
    if testResult is error {
        log:printError("Failed to connect to Telegram Bot API", testResult);
        return testResult;
    }
    
    log:printInfo("Telegram service initialized successfully");
}

// Send Telegram notification
public function sendTelegramNotification(TelegramDelivery delivery) returns DeliveryResult {
    if telegramClient is () || botToken is () {
        return {
            success: false,
            error: "Telegram service not initialized",
            deliveredCount: 0,
            failedCount: delivery.recipients.length()
        };
    }
    
    DeliveryResult result = {
        success: true,
        error: (),
        deliveredCount: 0,
        failedCount: 0
    };
    
    foreach TelegramRecipient recipient in delivery.recipients {
        error? msgResult = sendTelegramMessage(
            recipient.chatId,
            delivery.message,
            delivery.parseMode
        );
        
        if msgResult is error {
            result.failedCount += 1;
            result.success = false;
            log:printError(string `Failed to send Telegram message to ${recipient.chatId}`, msgResult);
        } else {
            result.deliveredCount += 1;
            log:printDebug(string `Telegram message sent successfully to ${recipient.chatId}`);
        }
    }
    
    log:printInfo(string `Telegram delivery completed: ${result.deliveredCount} sent, ${result.failedCount} failed`);
    return result;
}

// Send single Telegram message
function sendTelegramMessage(string chatId, string message, string parseMode = "HTML") returns error? {
    http:Client client = <http:Client>telegramClient;
    string token = <string>botToken;
    
    // Prepare message payload
    json payload = {
        "chat_id": chatId,
        "text": message,
        "parse_mode": parseMode,
        "disable_web_page_preview": true
    };
    
    // Send message
    http:Response response = check client->post(
        string `/bot${token}/sendMessage`,
        payload,
        headers = {
            "Content-Type": "application/json"
        }
    );
    
    json responseBody = check response.getJsonPayload();
    
    if response.statusCode != 200 || !<boolean>responseBody.ok {
        string errorDesc = responseBody.description is string ? <string>responseBody.description : "Unknown error";
        return error(string `Telegram API error: ${errorDesc}`);
    }
    
    return ();
}

// Send test Telegram message
public function sendTestTelegram(string chatId, string message) returns DeliveryResult {
    Config config = getConfig();
    
    if !config.features.testEndpoints {
        return {
            success: false,
            error: "Test endpoints disabled",
            deliveredCount: 0,
            failedCount: 1
        };
    }
    
    TelegramDelivery testDelivery = {
        id: "test-telegram",
        alertId: (),
        message: message,
        parseMode: "HTML",
        recipients: [{
            id: "test-recipient",
            chatId: chatId
        }],
        createdAt: time:utcNow()
    };
    
    return sendTelegramNotification(testDelivery);
}

// Test bot connection
function testBotConnection() returns error? {
    if telegramClient is () || botToken is () {
        return error("Telegram service not initialized");
    }
    
    http:Client client = <http:Client>telegramClient;
    string token = <string>botToken;
    
    // Get bot info as connectivity test
    http:Response response = check client->get(string `/bot${token}/getMe`);
    json responseBody = check response.getJsonPayload();
    
    if response.statusCode != 200 || !<boolean>responseBody.ok {
        string errorDesc = responseBody.description is string ? <string>responseBody.description : "Unknown error";
        return error(string `Telegram Bot API error: ${errorDesc}`);
    }
    
    json result = <json>responseBody.result;
    string botUsername = <string>result.username;
    log:printInfo(string `Telegram bot connected: @${botUsername}`);
    
    return ();
}

// Get Telegram service status
public function getTelegramServiceStatus() returns ServiceStatus {
    Config config = getConfig();
    
    if !config.features.telegramNotifications {
        return {
            enabled: false,
            healthy: false,
            lastError: "Telegram notifications disabled by configuration"
        };
    }
    
    if telegramClient is () || botToken is () {
        return {
            enabled: true,
            healthy: false,
            lastError: "Telegram service not initialized"
        };
    }
    
    // Test bot connectivity
    error? testResult = testBotConnection();
    
    return {
        enabled: true,
        healthy: testResult is (),
        lastError: testResult is error ? testResult.message() : ()
    };
}

// Format Telegram message for alert
public function formatTelegramMessage(Alert alert, string lang = "en") returns string {
    MultiLanguageText headlines = alert.headlines;
    MultiLanguageText advice = alert.advice;
    
    string headline = "";
    string adviceText = "";
    
    // Get localized text
    match lang {
        "si" => {
            headline = headlines.si ?: headlines.en;
            adviceText = advice.si ?: advice.en;
        }
        "ta" => {
            headline = headlines.ta ?: headlines.en;
            adviceText = advice.ta ?: advice.en;
        }
        _ => {
            headline = headlines.en;
            adviceText = advice.en;
        }
    }
    
    // Get alert level emoji
    string levelEmoji = getLevelEmoji(alert.level);
    string typeEmoji = getTypeEmoji(alert.alertType);
    
    // Format time
    string timeText = formatAlertTime(alert.issuedAt, lang);
    
    // Build HTML formatted message
    string message = string `${levelEmoji} <b>${alert.level.toString()} ${typeEmoji}</b>

<b>${headline}</b>

${adviceText}

<i>📅 Issued: ${timeText}</i>
<i>📊 Score: ${alert.score}/100</i>`;
    
    // Add expiration if present
    if alert.expiresAt is time:Utc {
        string expiresText = formatAlertTime(<time:Utc>alert.expiresAt, lang);
        message += string `
<i>⏰ Expires: ${expiresText}</i>`;
    }
    
    // Add sources
    if alert.sources.length() > 0 {
        string sourcesText = string:join(" ", ...alert.sources);
        message += string `
<i>📡 Sources: ${sourcesText}</i>`;
    }
    
    return message;
}

// Get emoji for alert level
function getLevelEmoji(AlertLevel level) returns string {
    match level {
        ADVISORY => {
            return "🟡";
        }
        WATCH => {
            return "🟠";
        }
        WARNING => {
            return "🔴";
        }
    }
}

// Get emoji for alert type
function getTypeEmoji(AlertType alertType) returns string {
    match alertType {
        RAIN => {
            return "🌧️";
        }
        FLOOD => {
            return "🌊";
        }
        HEAT => {
            return "🌡️";
        }
        AQI => {
            return "🏭";
        }
    }
}

// Set up webhook for receiving Telegram updates (for bot commands)
public function setupTelegramWebhook(string webhookUrl) returns error? {
    if telegramClient is () || botToken is () {
        return error("Telegram service not initialized");
    }
    
    http:Client client = <http:Client>telegramClient;
    string token = <string>botToken;
    
    json payload = {
        "url": webhookUrl,
        "allowed_updates": ["message", "callback_query"]
    };
    
    http:Response response = check client->post(
        string `/bot${token}/setWebhook`,
        payload,
        headers = {
            "Content-Type": "application/json"
        }
    );
    
    json responseBody = check response.getJsonPayload();
    
    if response.statusCode != 200 || !<boolean>responseBody.ok {
        string errorDesc = responseBody.description is string ? <string>responseBody.description : "Unknown error";
        return error(string `Failed to set webhook: ${errorDesc}`);
    }
    
    log:printInfo(string `Telegram webhook set to: ${webhookUrl}`);
    return ();
}

// Handle incoming Telegram webhook updates
public function handleTelegramUpdate(json update) returns error? {
    // Parse update type
    if update.hasKey("message") {
        return handleTelegramMessage(<json>update.message);
    }
    
    if update.hasKey("callback_query") {
        return handleTelegramCallbackQuery(<json>update.callback_query);
    }
    
    log:printDebug("Unhandled Telegram update type");
    return ();
}

// Handle incoming Telegram message
function handleTelegramMessage(json message) returns error? {
    string chatId = (<json>message.chat).id.toString();
    string? messageText = message.text is string ? <string>message.text : ();
    
    if messageText is () {
        return (); // Non-text message
    }
    
    log:printInfo(string `Telegram message received from ${chatId}: ${messageText}`);
    
    // Handle bot commands
    if messageText.startsWith("/start") {
        return sendWelcomeMessage(chatId);
    } else if messageText.startsWith("/help") {
        return sendHelpMessage(chatId);
    } else if messageText.startsWith("/status") {
        return sendStatusMessage(chatId);
    }
    
    return ();
}

// Handle Telegram callback query
function handleTelegramCallbackQuery(json callbackQuery) returns error? {
    string queryId = <string>callbackQuery.id;
    string? data = callbackQuery.data is string ? <string>callbackQuery.data : ();
    
    if data is () {
        return ();
    }
    
    log:printInfo(string `Telegram callback query: ${data}`);
    
    // Handle callback data
    if data.startsWith("subscribe_") {
        // Handle area subscription
        string areaId = data.substring(10);
        return handleAreaSubscription(queryId, areaId);
    }
    
    return ();
}

// Send welcome message
function sendWelcomeMessage(string chatId) returns error? {
    string message = `🌊 Welcome to ClimateDesk!

I'll send you real-time climate hazard alerts for your area.

Use /help to see available commands.`;
    
    return sendTelegramMessage(chatId, message);
}

// Send help message
function sendHelpMessage(string chatId) returns error? {
    string message = `🔧 ClimateDesk Bot Commands:

/start - Start using the bot
/help - Show this help message  
/status - Get system status
/subscribe [area] - Subscribe to alerts for an area
/unsubscribe - Unsubscribe from alerts

For support, contact your local emergency services.`;
    
    return sendTelegramMessage(chatId, message);
}

// Send status message
function sendStatusMessage(string chatId) returns error? {
    SystemStats|error stats = getSystemStats();
    
    string message = "";
    if stats is error {
        message = "❌ Unable to get system status";
    } else {
        message = string `📊 ClimateDesk Status:

🚨 Active Alerts: ${stats.activeAlerts}
📈 Alerts (24h): ${stats.alertsLast24h}
📮 Deliveries (24h): ${stats.deliveriesLast24h}

System is operational ✅`;
    }
    
    return sendTelegramMessage(chatId, message);
}

// Handle area subscription
function handleAreaSubscription(string queryId, string areaId) returns error? {
    // This would register the user for alerts in the specified area
    // For now, just acknowledge
    log:printInfo(string `Area subscription request for ${areaId}`);
    return ();
}
