// SMS notification delivery via Twilio
import ballerina/http;
import ballerina/log;
import ballerina/time;
import ballerina/mime;

// Twilio SMS client
http:Client? twilioClient = ();

// Initialize SMS service
public function initSmsService() returns error? {
    Config config = getConfig();
    
    if !config.features.smsNotifications {
        log:printInfo("SMS notifications disabled by configuration");
        return;
    }
    
    // Initialize Twilio client
    twilioClient = check new(
        url = "https://api.twilio.com/2010-04-01",
        auth = {
            username: config.twilio.accountSid,
            password: config.twilio.authToken
        }
    );
    
    log:printInfo("SMS service initialized with Twilio");
}

// Send SMS notification
public function sendSmsNotification(SmsDelivery delivery) returns DeliveryResult {
    if twilioClient is () {
        return {
            success: false,
            error: "SMS service not initialized",
            deliveredCount: 0,
            failedCount: delivery.recipients.length()
        };
    }
    
    Config config = getConfig();
    DeliveryResult result = {
        success: true,
        error: (),
        deliveredCount: 0,
        failedCount: 0
    };
    
    foreach SmsRecipient recipient in delivery.recipients {
        error? smsResult = sendSingleSms(
            config.twilio.fromNumber,
            recipient.phoneNumber,
            delivery.message,
            recipient.id
        );
        
        if smsResult is error {
            result.failedCount += 1;
            result.success = false;
            log:printError(string `Failed to send SMS to ${recipient.phoneNumber}`, smsResult);
        } else {
            result.deliveredCount += 1;
            log:printDebug(string `SMS sent successfully to ${recipient.phoneNumber}`);
        }
    }
    
    log:printInfo(string `SMS delivery completed: ${result.deliveredCount} sent, ${result.failedCount} failed`);
    return result;
}

// Send single SMS via Twilio
function sendSingleSms(string fromNumber, string toNumber, string message, string recipientId) returns error? {
    http:Client client = <http:Client>twilioClient;
    Config config = getConfig();
    
    // Prepare form data
    map<string> formData = {
        "From": fromNumber,
        "To": toNumber,
        "Body": message
    };
    
    string payload = "";
    foreach string key in formData.keys() {
        if payload.length() > 0 {
            payload += "&";
        }
        payload += key + "=" + formData.get(key);
    }
    
    // Send SMS
    http:Response response = check client->post(
        string `/Accounts/${config.twilio.accountSid}/Messages.json`,
        payload,
        headers = {
            "Content-Type": "application/x-www-form-urlencoded"
        }
    );
    
    if response.statusCode != 201 {
        json responseBody = check response.getJsonPayload();
        return error(string `Twilio API error: ${responseBody.toString()}`);
    }
    
    // Parse response to get message SID
    json responseBody = check response.getJsonPayload();
    string messageSid = <string>responseBody.sid;
    
    log:printDebug(string `SMS sent with SID: ${messageSid} to ${toNumber}`);
    return ();
}

// Send test SMS
public function sendTestSms(string phoneNumber, string message) returns DeliveryResult {
    Config config = getConfig();
    
    if !config.features.testEndpoints {
        return {
            success: false,
            error: "Test endpoints disabled",
            deliveredCount: 0,
            failedCount: 1
        };
    }
    
    SmsDelivery testDelivery = {
        id: "test-sms",
        alertId: (),
        message: message,
        recipients: [{
            id: "test-recipient",
            phoneNumber: phoneNumber
        }],
        createdAt: time:utcNow()
    };
    
    return sendSmsNotification(testDelivery);
}

// Get SMS service status
public function getSmsServiceStatus() returns ServiceStatus {
    Config config = getConfig();
    
    if !config.features.smsNotifications {
        return {
            enabled: false,
            healthy: false,
            lastError: "SMS notifications disabled by configuration"
        };
    }
    
    if twilioClient is () {
        return {
            enabled: true,
            healthy: false,
            lastError: "SMS service not initialized"
        };
    }
    
    // Test Twilio connectivity
    boolean healthy = testTwilioConnection();
    
    return {
        enabled: true,
        healthy: healthy,
        lastError: healthy ? () : "Failed to connect to Twilio API"
    };
}

// Test Twilio API connectivity
function testTwilioConnection() returns boolean {
    if twilioClient is () {
        return false;
    }
    
    http:Client client = <http:Client>twilioClient;
    Config config = getConfig();
    
    // Try to fetch account info as a health check
    http:Response|error response = client->get(string `/Accounts/${config.twilio.accountSid}.json`);
    
    if response is error {
        log:printError("Twilio connectivity test failed", response);
        return false;
    }
    
    return response.statusCode == 200;
}

// Format SMS message for alert
public function formatSmsMessage(Alert alert, string lang = "en") returns string {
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
    
    // Format message
    string levelText = alert.level.toString();
    string timeText = formatAlertTime(alert.issuedAt, lang);
    
    string message = string `🚨 ${levelText} - ${headline}
    
${adviceText}

Issued: ${timeText}
Score: ${alert.score}/100`;
    
    // Add expiration if present
    if alert.expiresAt is time:Utc {
        string expiresText = formatAlertTime(<time:Utc>alert.expiresAt, lang);
        message += string `
Expires: ${expiresText}`;
    }
    
    // Truncate if too long (SMS limit is ~160 chars for single message)
    if message.length() > 1500 { // Allow for longer messages with concatenation
        message = message.substring(0, 1497) + "...";
    }
    
    return message;
}

// Format alert time for display
function formatAlertTime(time:Utc timestamp, string lang) returns string {
    // Convert to local time (assuming Colombo timezone +05:30)
    time:Utc localTime = time:utcAddSeconds(timestamp, 19800); // +5.5 hours
    
    // Format time string (simplified - in production use proper i18n)
    string timeStr = localTime.toString();
    
    match lang {
        "si" => {
            return timeStr; // Would format in Sinhala
        }
        "ta" => {
            return timeStr; // Would format in Tamil
        }
        _ => {
            return timeStr;
        }
    }
}
