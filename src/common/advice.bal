// Message templating and language fallback for alerts
import ballerina/io;
import ballerina/lang.'string;
import ballerina/file;
import ballerina/time;

// Message templates loaded from configuration
map<json> messageTemplates = {};

// Load message templates from language files
public function loadMessageTemplates(string configPath = "./config/messages") returns error? {
    string[] languages = ["en", "si", "ta"];
    
    foreach string lang in languages {
        string filePath = string `${configPath}/${lang}.json`;
        
        if check file:exists(filePath) {
            string content = check io:fileReadString(filePath);
            json|error templateData = content.fromJsonString();
            
            if templateData is json {
                messageTemplates[lang] = templateData;
            }
        }
    }
}

// Generate alert headlines with language fallback
public function generateAlertHeadlines(AlertType alertType, AlertLevel level, Area area, string userLang = "en") returns AlertHeadlines {
    AlertHeadlines headlines = {en: ""};
    
    // Generate for each supported language
    string[] languages = ["en", "si", "ta"];
    
    foreach string lang in languages {
        string? headline = generateHeadlineForLanguage(alertType, level, area, lang);
        
        if headline is string {
            if lang == "en" {
                headlines.en = headline;
            } else if lang == "si" {
                headlines.si = headline;
            } else if lang == "ta" {
                headlines.ta = headline;
            }
        }
    }
    
    // Apply fallback logic
    headlines = applyLanguageFallback(headlines, userLang);
    
    return headlines;
}

// Generate alert advice with language fallback
public function generateAlertAdvice(AlertType alertType, AlertLevel level, Area area, string userLang = "en") returns AlertAdvice {
    AlertAdvice advice = {en: ""};
    
    // Generate for each supported language
    string[] languages = ["en", "si", "ta"];
    
    foreach string lang in languages {
        string? adviceText = generateAdviceForLanguage(alertType, level, area, lang);
        
        if adviceText is string {
            if lang == "en" {
                advice.en = adviceText;
            } else if lang == "si" {
                advice.si = adviceText;
            } else if lang == "ta" {
                advice.ta = adviceText;
            }
        }
    }
    
    // Apply fallback logic
    advice = applyAdviceFallback(advice, userLang);
    
    return advice;
}

// Generate headline for specific language
function generateHeadlineForLanguage(AlertType alertType, AlertLevel level, Area area, string lang) returns string? {
    json? templates = messageTemplates[lang];
    if templates is () {
        return ();
    }
    
    // Navigate to alert type names
    json|error typeNames = templates.alerts.types;
    if typeNames is error {
        return ();
    }
    
    json|error typeName = typeNames[alertType];
    if typeName is error || !(typeName is string) {
        return ();
    }
    
    json|error levelNames = templates.alerts.levels;
    if levelNames is error {
        return ();
    }
    
    json|error levelName = levelNames[level];
    if levelName is error || !(levelName is string) {
        return ();
    }
    
    // Combine type and level for headline
    return string `${<string>levelName}: ${<string>typeName} in ${area.name}`;
}

// Generate advice for specific language
function generateAdviceForLanguage(AlertType alertType, AlertLevel level, Area area, string lang) returns string? {
    json? templates = messageTemplates[lang];
    if templates is () {
        return ();
    }
    
    // Get advice template
    json|error adviceTemplates = templates.advice;
    if adviceTemplates is error {
        return ();
    }
    
    json|error typeAdvice = adviceTemplates[alertType];
    if typeAdvice is error {
        return ();
    }
    
    json|error detailedAdvice = typeAdvice.detailed;
    if detailedAdvice is error || !(detailedAdvice is string) {
        // Fallback to short advice
        json|error shortAdvice = typeAdvice.short;
        if shortAdvice is string {
            return <string>shortAdvice;
        }
        return ();
    }
    
    return <string>detailedAdvice;
}

// Apply language fallback for headlines
function applyLanguageFallback(AlertHeadlines headlines, string userLang) returns AlertHeadlines {
    // If user's preferred language is missing, fall back to English
    if userLang == "si" && headlines.si is () {
        headlines.si = string `${headlines.en} [en]`;
    }
    
    if userLang == "ta" && headlines.ta is () {
        headlines.ta = string `${headlines.en} [en]`;
    }
    
    // Ensure English is always present
    if headlines.en.length() == 0 {
        headlines.en = "Alert";
    }
    
    return headlines;
}

// Apply language fallback for advice
function applyAdviceFallback(AlertAdvice advice, string userLang) returns AlertAdvice {
    // If user's preferred language is missing, fall back to English
    if userLang == "si" && advice.si is () {
        advice.si = string `${advice.en} [en]`;
    }
    
    if userLang == "ta" && advice.ta is () {
        advice.ta = string `${advice.en} [en]`;
    }
    
    // Ensure English is always present
    if advice.en.length() == 0 {
        advice.en = "Please take appropriate precautions.";
    }
    
    return advice;
}

// Generate SMS message
public function generateSmsMessage(Alert alert, Area area, string lang = "en", string? tinyUrl = ()) returns string {
    string headline = getHeadlineForLanguage(alert.headlines, lang);
    string advice = getShortAdviceForLanguage(alert.advice, lang);
    string url = tinyUrl ?: "climatedesk.org";
    
    // Get SMS template if available
    json? templates = messageTemplates[lang];
    string template = "";
    
    if templates is json {
        json|error smsTemplates = templates.templates.sms;
        if smsTemplates is json {
            json|error typeTemplates = smsTemplates[alert.alertType];
            if typeTemplates is json {
                json|error levelTemplate = typeTemplates[alert.level];
                if levelTemplate is string {
                    template = <string>levelTemplate;
                }
            }
        }
    }
    
    // If no template found, use default format
    if template.length() == 0 {
        template = "[{level}] {headline} - {advice} {url}";
    }
    
    // Replace placeholders
    string message = template;
    message = 'string:replace(message, "{level}", alert.level);
    message = 'string:replace(message, "{headline}", headline);
    message = 'string:replace(message, "{advice}", advice);
    message = 'string:replace(message, "{area}", area.name);
    message = 'string:replace(message, "{url}", url);
    
    // Truncate if too long (SMS limit typically 160-320 chars)
    if message.length() > 320 {
        message = message.substring(0, 317) + "...";
    }
    
    return message;
}

// Generate Telegram message
public function generateTelegramMessage(Alert alert, Area area, string lang = "en") returns string {
    string headline = getHeadlineForLanguage(alert.headlines, lang);
    string advice = getAdviceForLanguage(alert.advice, lang);
    
    // Get Telegram template if available
    json? templates = messageTemplates[lang];
    string template = "";
    
    if templates is json {
        json|error telegramTemplates = templates.templates.telegram;
        if telegramTemplates is json {
            json|error typeTemplates = telegramTemplates[alert.alertType];
            if typeTemplates is json {
                json|error levelTemplate = typeTemplates[alert.level];
                if levelTemplate is string {
                    template = <string>levelTemplate;
                }
            }
        }
    }
    
    // If no template found, use default format
    if template.length() == 0 {
        template = "🚨 **{level}**\n\n{headline}\n\n{advice}\n\nArea: {area}\nExpires: {expires}";
    }
    
    // Format expiry time
    string expiryTime = "Not specified";
    if alert.expiresAt is time:Utc {
        expiryTime = time:utcToString(alert.expiresAt);
    }
    
    // Replace placeholders
    string message = template;
    message = 'string:replace(message, "{level}", alert.level);
    message = 'string:replace(message, "{headline}", headline);
    message = 'string:replace(message, "{advice}", advice);
    message = 'string:replace(message, "{area}", area.name);
    message = 'string:replace(message, "{expires}", expiryTime);
    
    return message;
}

// Generate IVR (voice) message
public function generateIvrMessage(Alert alert, Area area, string lang = "en") returns string {
    // Get IVR template if available
    json? templates = messageTemplates[lang];
    string template = "";
    
    if templates is json {
        json|error ivrTemplates = templates.templates.ivr;
        if ivrTemplates is json {
            json|error typeTemplates = ivrTemplates[alert.alertType];
            if typeTemplates is json {
                json|error levelTemplate = typeTemplates[alert.level];
                if levelTemplate is string {
                    template = <string>levelTemplate;
                }
            }
        }
    }
    
    // If no template found, use default format
    if template.length() == 0 {
        string headline = getHeadlineForLanguage(alert.headlines, lang);
        string advice = getShortAdviceForLanguage(alert.advice, lang);
        template = string `${headline}. ${advice}`;
    }
    
    // Replace placeholders
    string message = template;
    message = 'string:replace(message, "{area}", area.name);
    
    // Keep IVR messages concise (under 30 seconds when spoken)
    if message.length() > 200 {
        message = message.substring(0, 197) + "...";
    }
    
    return message;
}

// Get headline in specific language with fallback
function getHeadlineForLanguage(AlertHeadlines headlines, string lang) returns string {
    match lang {
        "si" => {
            return headlines.si ?: headlines.en;
        }
        "ta" => {
            return headlines.ta ?: headlines.en;
        }
        _ => {
            return headlines.en;
        }
    }
}

// Get advice in specific language with fallback
function getAdviceForLanguage(AlertAdvice advice, string lang) returns string {
    match lang {
        "si" => {
            return advice.si ?: advice.en;
        }
        "ta" => {
            return advice.ta ?: advice.en;
        }
        _ => {
            return advice.en;
        }
    }
}

// Get short advice for SMS/IVR
function getShortAdviceForLanguage(AlertAdvice advice, string lang) returns string {
    string fullAdvice = getAdviceForLanguage(advice, lang);
    
    // Extract first sentence or truncate
    int periodIndex = fullAdvice.indexOf(".");
    if periodIndex != () && periodIndex < 100 {
        return fullAdvice.substring(0, periodIndex + 1);
    }
    
    // Truncate if too long
    if fullAdvice.length() > 80 {
        return fullAdvice.substring(0, 77) + "...";
    }
    
    return fullAdvice;
}

// Generate message placeholders for templating
public function generateMessagePlaceholders(Alert alert, Area area) returns record {|string area; string level; string url; string expires;|} {
    string expiryTime = "Not specified";
    if alert.expiresAt is time:Utc {
        expiryTime = time:utcToString(alert.expiresAt);
    }
    
    return {
        area: area.name,
        level: alert.level,
        url: "climatedesk.org/alert/" + alert.id,
        expires: expiryTime
    };
}

// Validate message length for different channels
public function validateMessageLength(string message, DeliveryChannel channel) returns boolean {
    match channel {
        SMS => {
            return message.length() <= 320;
        }
        TELEGRAM => {
            return message.length() <= 4096;
        }
        IVR => {
            return message.length() <= 200; // ~30 seconds when spoken
        }
    }
}

// Get supported languages
public function getSupportedLanguages() returns string[] {
    return ["en", "si", "ta"];
}

// Check if language is supported
public function isLanguageSupported(string lang) returns boolean {
    return ["en", "si", "ta"].indexOf(lang) != ();
}

// Get default language fallback chain
public function getLanguageFallbackChain(string userLang, string? cityDefault = ()) returns string[] {
    string[] chain = [userLang];
    
    if cityDefault is string && chain.indexOf(cityDefault) == () {
        chain.push(cityDefault);
    }
    
    if chain.indexOf("en") == () {
        chain.push("en");
    }
    
    return chain;
}
