// Notification fanout service - coordinates multi-channel delivery
import ballerina/log;
import ballerina/time;
import ballerina/uuid;
import ballerina/task;

// Delivery queue for async processing
map<PendingDelivery> deliveryQueue = {};

// Initialize notification fanout service
public function initNotificationService() returns error? {
    Config config = getConfig();
    
    // Initialize individual notification services
    check initSmsService();
    check initTelegramService();
    check initIvrService();
    
    // Start delivery worker
    if config.features.backgroundDelivery {
        _ = check task:scheduleJobRecurByFrequency(new DeliveryWorker(), 30.0); // Every 30 seconds
        log:printInfo("Notification delivery worker started");
    }
    
    log:printInfo("Notification fanout service initialized");
}

// Fanout alert to all subscribed channels
public function fanoutAlert(Alert alert) returns error? {
    log:printInfo(string `Starting fanout for alert ${alert.id}`);
    
    // Get all subscriptions for the alert area
    Subscription[]|error subscriptions = getSubscriptionsByArea(alert.areaId);
    if subscriptions is error {
        log:printError(string `Failed to get subscriptions for area ${alert.areaId}`, subscriptions);
        return subscriptions;
    }
    
    // Filter subscriptions based on alert criteria
    Subscription[] matchingSubscriptions = [];
    foreach Subscription sub in subscriptions {
        if subscriptionMatchesAlert(sub, alert) {
            matchingSubscriptions.push(sub);
        }
    }
    
    if matchingSubscriptions.length() == 0 {
        log:printInfo(string `No matching subscriptions found for alert ${alert.id}`);
        return;
    }
    
    log:printInfo(string `Found ${matchingSubscriptions.length()} matching subscriptions for alert ${alert.id}`);
    
    // Group subscriptions by channel
    map<Subscription[]> subscriptionsByChannel = {};
    foreach Subscription sub in matchingSubscriptions {
        string channelKey = sub.channel.toString();
        if !subscriptionsByChannel.hasKey(channelKey) {
            subscriptionsByChannel[channelKey] = [];
        }
        subscriptionsByChannel[channelKey].push(sub);
    }
    
    // Create delivery record
    Delivery delivery = {
        id: uuid:createType4AsString(),
        alertId: alert.id,
        channel: MULTI, // Multi-channel delivery
        audienceSize: matchingSubscriptions.length(),
        sent: 0,
        delivered: 0,
        failed: 0,
        errorDetails: (),
        createdAt: time:utcNow(),
        completedAt: ()
    };
    
    check insertDelivery(delivery);
    
    // Send to each channel
    int totalSent = 0;
    int totalDelivered = 0;
    int totalFailed = 0;
    json[] errorDetails = [];
    
    foreach string channelKey in subscriptionsByChannel.keys() {
        Subscription[] channelSubs = subscriptionsByChannel[channelKey];
        DeliveryChannel channel = check DeliveryChannel.fromString(channelKey);
        
        log:printInfo(string `Sending alert ${alert.id} to ${channelSubs.length()} ${channel} subscribers`);
        
        error? channelResult = sendToChannel(alert, channel, channelSubs);
        if channelResult is error {
            log:printError(string `Failed to send to ${channel} channel`, channelResult);
            totalFailed += channelSubs.length();
            errorDetails.push({
                "channel": channelKey,
                "error": channelResult.message(),
                "count": channelSubs.length()
            });
        } else {
            totalDelivered += channelSubs.length();
        }
        
        totalSent += channelSubs.length();
    }
    
    // Update delivery stats
    json? errorDetailsJson = errorDetails.length() > 0 ? errorDetails : ();
    check updateDeliveryStats(delivery.id, totalSent, totalDelivered, totalFailed, errorDetailsJson);
    
    log:printInfo(string `Alert ${alert.id} fanout completed: ${totalDelivered}/${totalSent} delivered successfully`);
}

// Check if subscription matches alert criteria
function subscriptionMatchesAlert(Subscription subscription, Alert alert) returns boolean {
    // Check if subscription is active
    if !subscription.active {
        return false;
    }
    
    // Check minimum alert level
    if !alertLevelMeetsMinimum(alert.level, subscription.minLevel) {
        return false;
    }
    
    // Check alert type filter
    if subscription.types.length() > 0 && !subscription.types.includes(alert.alertType) {
        return false;
    }
    
    // Check quiet hours
    if isInQuietHours(subscription) {
        // Allow emergency alerts (warnings) during quiet hours
        if alert.level != WARNING {
            return false;
        }
    }
    
    return true;
}

// Check if alert level meets minimum subscription level
function alertLevelMeetsMinimum(AlertLevel alertLevel, AlertLevel minLevel) returns boolean {
    // Level hierarchy: Advisory (1) < Watch (2) < Warning (3)
    int alertLevelValue = alertLevel == ADVISORY ? 1 : (alertLevel == WATCH ? 2 : 3);
    int minLevelValue = minLevel == ADVISORY ? 1 : (minLevel == WATCH ? 2 : 3);
    
    return alertLevelValue >= minLevelValue;
}

// Check if current time is in subscription's quiet hours
function isInQuietHours(Subscription subscription) returns boolean {
    if subscription.quietHoursStart is () || subscription.quietHoursEnd is () {
        return false; // No quiet hours configured
    }
    
    int startHour = <int>subscription.quietHoursStart;
    int endHour = <int>subscription.quietHoursEnd;
    
    // Get current hour in local timezone (Colombo +05:30)
    time:Utc now = time:utcNow();
    time:Utc localTime = time:utcAddSeconds(now, 19800); // +5.5 hours
    
    // Extract hour from timestamp (simplified)
    int currentHour = <int>(localTime[1] / 3600) % 24;
    
    // Handle quiet hours that cross midnight
    if startHour <= endHour {
        return currentHour >= startHour && currentHour < endHour;
    } else {
        return currentHour >= startHour || currentHour < endHour;
    }
}

// Send alert to specific channel
function sendToChannel(Alert alert, DeliveryChannel channel, Subscription[] subscriptions) returns error? {
    match channel {
        SMS => {
            return sendSmsToSubscriptions(alert, subscriptions);
        }
        TELEGRAM => {
            return sendTelegramToSubscriptions(alert, subscriptions);
        }
        IVR => {
            return sendIvrToSubscriptions(alert, subscriptions);
        }
        _ => {
            return error(string `Unsupported delivery channel: ${channel}`);
        }
    }
}

// Send SMS to subscriptions
function sendSmsToSubscriptions(Alert alert, Subscription[] subscriptions) returns error? {
    SmsRecipient[] recipients = [];
    
    foreach Subscription sub in subscriptions {
        recipients.push({
            id: sub.id,
            phoneNumber: sub.address
        });
    }
    
    // Use first subscription's language as default, or fall back to English
    string lang = subscriptions.length() > 0 ? subscriptions[0].lang : "en";
    
    SmsDelivery smsDelivery = {
        id: uuid:createType4AsString(),
        alertId: alert.id,
        message: formatSmsMessage(alert, lang),
        recipients: recipients,
        createdAt: time:utcNow()
    };
    
    DeliveryResult result = sendSmsNotification(smsDelivery);
    
    if !result.success && result.error is string {
        return error(<string>result.error);
    }
    
    return ();
}

// Send Telegram to subscriptions
function sendTelegramToSubscriptions(Alert alert, Subscription[] subscriptions) returns error? {
    TelegramRecipient[] recipients = [];
    
    foreach Subscription sub in subscriptions {
        recipients.push({
            id: sub.id,
            chatId: sub.address
        });
    }
    
    // Use first subscription's language as default
    string lang = subscriptions.length() > 0 ? subscriptions[0].lang : "en";
    
    TelegramDelivery telegramDelivery = {
        id: uuid:createType4AsString(),
        alertId: alert.id,
        message: formatTelegramMessage(alert, lang),
        parseMode: "HTML",
        recipients: recipients,
        createdAt: time:utcNow()
    };
    
    DeliveryResult result = sendTelegramNotification(telegramDelivery);
    
    if !result.success && result.error is string {
        return error(<string>result.error);
    }
    
    return ();
}

// Send IVR to subscriptions
function sendIvrToSubscriptions(Alert alert, Subscription[] subscriptions) returns error? {
    IvrRecipient[] recipients = [];
    
    foreach Subscription sub in subscriptions {
        recipients.push({
            id: sub.id,
            phoneNumber: sub.address
        });
    }
    
    // Use first subscription's language as default
    string lang = subscriptions.length() > 0 ? subscriptions[0].lang : "en";
    
    IvrDelivery ivrDelivery = {
        id: uuid:createType4AsString(),
        alertId: alert.id,
        message: formatIvrMessage(alert, lang),
        lang: lang,
        recipients: recipients,
        createdAt: time:utcNow()
    };
    
    DeliveryResult result = sendIvrNotification(ivrDelivery);
    
    if !result.success && result.error is string {
        return error(<string>result.error);
    }
    
    return ();
}

// Queue delivery for async processing
public function queueDelivery(Alert alert) returns error? {
    string deliveryId = uuid:createType4AsString();
    
    PendingDelivery pendingDelivery = {
        id: deliveryId,
        alert: alert,
        attempts: 0,
        maxAttempts: 3,
        queuedAt: time:utcNow(),
        nextAttemptAt: time:utcNow()
    };
    
    deliveryQueue[deliveryId] = pendingDelivery;
    
    log:printInfo(string `Alert ${alert.id} queued for delivery: ${deliveryId}`);
    return ();
}

// Background delivery worker
service class DeliveryWorker {
    *task:Job;
    
    public function execute() {
        time:Utc now = time:utcNow();
        string[] deliveriesProcessed = [];
        
        foreach string deliveryId in deliveryQueue.keys() {
            PendingDelivery? pending = deliveryQueue[deliveryId];
            if pending is () {
                continue;
            }
            
            // Check if it's time to attempt delivery
            if pending.nextAttemptAt > now {
                continue;
            }
            
            log:printDebug(string `Processing queued delivery: ${deliveryId} (attempt ${pending.attempts + 1})`);
            
            error? result = fanoutAlert(pending.alert);
            
            if result is error {
                pending.attempts += 1;
                
                if pending.attempts >= pending.maxAttempts {
                    log:printError(string `Delivery ${deliveryId} failed after ${pending.maxAttempts} attempts`, result);
                    deliveriesProcessed.push(deliveryId);
                } else {
                    // Schedule retry with exponential backoff
                    int backoffSeconds = pending.attempts * pending.attempts * 60; // 1min, 4min, 9min
                    pending.nextAttemptAt = time:utcAddSeconds(now, backoffSeconds);
                    log:printWarn(string `Delivery ${deliveryId} failed, retrying in ${backoffSeconds} seconds`);
                }
            } else {
                log:printInfo(string `Delivery ${deliveryId} completed successfully`);
                deliveriesProcessed.push(deliveryId);
            }
        }
        
        // Remove completed/failed deliveries from queue
        foreach string deliveryId in deliveriesProcessed {
            _ = deliveryQueue.remove(deliveryId);
        }
        
        if deliveriesProcessed.length() > 0 {
            log:printDebug(string `Delivery worker processed ${deliveriesProcessed.length()} deliveries`);
        }
    }
}

// Get notification service status
public function getNotificationServiceStatus() returns NotificationServiceStatus {
    ServiceStatus smsStatus = getSmsServiceStatus();
    ServiceStatus telegramStatus = getTelegramServiceStatus();
    ServiceStatus ivrStatus = getIvrServiceStatus();
    
    return {
        sms: smsStatus,
        telegram: telegramStatus,
        ivr: ivrStatus,
        queueSize: deliveryQueue.length()
    };
}

// Get delivery statistics
public function getDeliveryStats(string? alertId = ()) returns DeliveryStats|error {
    // This would query the database for delivery statistics
    // For now, return sample data
    return {
        totalDeliveries: 0,
        successfulDeliveries: 0,
        failedDeliveries: 0,
        averageDeliveryTime: 0.0,
        deliveriesByChannel: {
            sms: 0,
            telegram: 0,
            ivr: 0
        }
    };
}
