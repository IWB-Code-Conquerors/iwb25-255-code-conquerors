// Common data models for ClimateDesk
import ballerina/time;
import ballerina/uuid;

// Geographic area representation
public type Area record {|
    string id;
    string name;
    decimal centerLat;
    decimal centerLon;
    int population = 0;
    time:Utc createdAt?;
    time:Utc updatedAt?;
|};

// Alert types and levels
public enum AlertType {
    RAIN = "RAIN",
    FLOOD = "FLOOD", 
    HEAT = "HEAT",
    AQI = "AQI"
}

public enum AlertLevel {
    ADVISORY = "Advisory",
    WATCH = "Watch",
    WARNING = "Warning"
}

// Processed climate alert
public type Alert record {|
    string id = uuid:createType1AsString();
    string areaId;
    AlertType alertType;
    AlertLevel level;
    int score; // 0-100
    AlertHeadlines headlines;
    AlertAdvice advice;
    time:Utc issuedAt = time:utcNow();
    time:Utc? expiresAt = ();
    string signature; // deduplication key
    SourceInfo[] sources = [];
    ScoreFactors factorBreakdown;
    time:Utc createdAt = time:utcNow();
    time:Utc updatedAt = time:utcNow();
|};

// Multi-language alert content
public type AlertHeadlines record {|
    string en;
    string? si = ();
    string? ta = ();
|};

public type AlertAdvice record {|
    string en;
    string? si = ();
    string? ta = ();
|};

// Source attribution information
public type SourceInfo record {|
    string name;
    decimal confidence; // 0.0-1.0
    string? sourceType = ();
    time:Utc? timestamp = ();
|};

// Severity scoring factor breakdown
public type ScoreFactors record {|
    decimal baseType;
    decimal probability;
    decimal intensity;
    decimal population;
    decimal trend;
    decimal decay;
|};

// Raw source event before processing
public type SourceEvent record {|
    string id = uuid:createType1AsString();
    string source;
    string eventType; // raw type before normalization
    decimal? lat = ();
    decimal? lon = ();
    string? areaId = ();
    time:Utc startedAt;
    time:Utc? endsAt = ();
    string? rawText = ();
    decimal? severityHint = (); // 0.0-1.0
    decimal? probability = (); // 0.0-1.0
    json? rawData = ();
    time:Utc processedAt = time:utcNow();
    time:Utc createdAt = time:utcNow();
|};

// Message delivery tracking
public type Delivery record {|
    string id = uuid:createType1AsString();
    string alertId;
    DeliveryChannel channel;
    int audienceSize = 0;
    int sent = 0;
    int delivered = 0;
    int failed = 0;
    json? errorDetails = ();
    time:Utc createdAt = time:utcNow();
    time:Utc? completedAt = ();
|};

public enum DeliveryChannel {
    SMS = "sms",
    TELEGRAM = "telegram",
    IVR = "ivr"
}

// User subscription preferences
public type Subscription record {|
    string id = uuid:createType1AsString();
    DeliveryChannel channel;
    string address; // phone or telegram chat_id
    string areaId;
    string lang = "en";
    boolean active = true;
    AlertLevel minLevel = ADVISORY;
    AlertType[] types = [RAIN, FLOOD, HEAT, AQI];
    int? quietHoursStart = ();
    int? quietHoursEnd = ();
    time:Utc createdAt = time:utcNow();
    time:Utc updatedAt = time:utcNow();
|};

// Data ingestion state tracking
public type IngestState record {|
    string key;
    time:Utc? lastRun = ();
    time:Utc? lastSuccess = ();
    string? lastError = ();
    int runCount = 0;
    int errorCount = 0;
    json metadata = {};
    time:Utc createdAt = time:utcNow();
    time:Utc updatedAt = time:utcNow();
|};

// User authentication and authorization
public type User record {|
    string id = uuid:createType1AsString();
    string email;
    UserRole role;
    string? name = ();
    string? organization = ();
    boolean active = true;
    time:Utc? lastLogin = ();
    time:Utc createdAt = time:utcNow();
    time:Utc updatedAt = time:utcNow();
|};

public enum UserRole {
    PUBLIC = "public",
    OFFICIAL = "official",
    NGO = "ngo"
}

// API request/response types
public type CreateAlertRequest record {|
    string areaId;
    AlertType alertType;
    AlertHeadlines headlines;
    AlertAdvice advice;
    time:Utc? expiresAt = ();
    int? overrideScore = (); // manual score override
|};

public type AlertQueryParams record {|
    string? areaId = ();
    time:Utc? since = ();
    AlertLevel? level = ();
    AlertType? alertType = ();
    int 'limit = 20;
    int offset = 0;
|};

public type AreaQueryParams record {|
    int 'limit = 50;
    int offset = 0;
|};

// API response wrappers
public type AlertsResponse record {|
    Alert[] alerts;
    int total;
    int 'limit;
    int offset;
|};

public type AreasResponse record {|
    Area[] areas;
    int total;
    int 'limit;
    int offset;
|};

// Error response
public type ErrorResponse record {|
    string 'error;
    string message;
    string? code = ();
    time:Utc timestamp = time:utcNow();
|};

// Health check response
public type HealthResponse record {|
    boolean ok;
    boolean db;
    time:Utc? lastIngest = ();
    string 'version = "0.1.0";
    int uptime; // seconds
|};

// WebSocket message types
public type WSMessage record {|
    string messageType; // "alert_created", "alert_updated", "alert_expired"
    Alert? alert = ();
    string? areaId = ();
    time:Utc timestamp = time:utcNow();
|};

// Configuration types
public type SeverityWeights record {|
    decimal weightType = 0.3;
    decimal weightProbability = 0.2;
    decimal weightIntensity = 0.25;
    decimal weightPopulation = 0.15;
    decimal weightTrend = 0.1;
    decimal weightDecay = 0.05;
|};

public type AlertThresholds record {|
    int advisoryMin = 0;
    int watchMin = 40;
    int warningMin = 70;
|};

// Location-related types
public type Coordinates record {|
    decimal lat;
    decimal lon;
|};

public type BoundingBox record {|
    decimal minLat;
    decimal minLon;
    decimal maxLat;
    decimal maxLon;
|};

// Dry-run scenario types
public type DryRunScenario record {|
    string name;
    string description;
    SourceEvent[] events;
    json metadata = {};
|};

// Message template types
public type MessageTemplate record {|
    string template;
    record {|string area; string level; string url; string expires;|} placeholders;
|};

// System statistics
public type SystemStats record {|
    int totalAlerts;
    int activeAlerts;
    int alertsLast24h;
    int totalDeliveries;
    int deliveriesLast24h;
    record {|int advisory; int watch; int warning;|} alertsByLevel;
    record {|int rain; int flood; int heat; int aqi;|} alertsByType;
    time:Utc lastUpdated = time:utcNow();
|};
