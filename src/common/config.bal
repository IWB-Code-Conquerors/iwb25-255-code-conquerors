// Configuration management - environment variables, feature flags, settings
import ballerina/os;
import ballerina/lang.'int;
import ballerina/lang.'boolean;
import ballerina/lang.decimal;

// Application configuration
public type Config record {|
    ServerConfig server;
    DatabaseConfig database;
    SecurityConfig security;
    FeatureFlags features;
    ProviderConfig providers;
    ScoringConfig scoring;
    SchedulingConfig scheduling;
    MessagingConfig messaging;
    LoggingConfig logging;
    GeospatialConfig geospatial;
    DeduplicationConfig deduplication;
|};

public type ServerConfig record {|
    string host = "0.0.0.0";
    int port = 8080;
    string wsHost = "0.0.0.0";
    int wsPort = 8081;
    string timezone = "Asia/Colombo";
|};

public type DatabaseConfig record {|
    string host = "localhost";
    int port = 5432;
    string name = "climatedesk";
    string username = "climatedesk";
    string password = "climatedesk";
    int maxPoolSize = 10;
    int connectionTimeout = 30000;
    boolean autoMigrate = true;
|};

public type SecurityConfig record {|
    string oidcIssuerUrl = "";
    string oidcJwksUrl = "";
    string oidcAudience = "climatedesk";
    string oidcClientId = "";
    string oidcClientSecret = "";
    boolean devBypassAuth = true;
|};

public type FeatureFlags record {|
    boolean smsEnabled = false;
    boolean telegramEnabled = true;
    boolean ivrStubEnabled = true;
    boolean dryrunEnabled = true;
    boolean rateLimitEnabled = true;
|};

public type ProviderConfig record {|
    TwilioConfig twilio;
    TelegramConfig telegram;
|};

public type TwilioConfig record {|
    string accountSid = "";
    string authToken = "";
    string fromNumber = "";
|};

public type TelegramConfig record {|
    string botToken = "";
|};

public type ScoringConfig record {|
    SeverityWeights weights;
    AlertThresholds thresholds;
|};

public type SchedulingConfig record {|
    int ingestIntervalMinutes = 5;
    int housekeepingIntervalMinutes = 60;
    int weatherFetchIntervalMinutes = 15;
    int aqiFetchIntervalMinutes = 30;
|};

public type MessagingConfig record {|
    int smsMaxLength = 320;
    int telegramMaxLength = 4096;
    int quietHoursStart = 22;
    int quietHoursEnd = 6;
    int maxRetries = 3;
    int retryDelaySeconds = 30;
|};

public type LoggingConfig record {|
    string level = "INFO";
    string format = "json";
    boolean includeLocation = false;
|};

public type GeospatialConfig record {|
    int geohashPrecision = 6;
    decimal maxDistanceKm = 50.0d;
|};

public type DeduplicationConfig record {|
    int timeBucketMinutes = 30;
    decimal textSimilarityThreshold = 0.8d;
|};

// Global configuration instance
Config appConfig = loadConfiguration();

// Load configuration from environment variables
public function loadConfiguration() returns Config {
    return {
        server: {
            host: os:getEnv("APP_HOST") ?: "0.0.0.0",
            port: getIntEnv("APP_PORT", 8080),
            wsHost: os:getEnv("WS_HOST") ?: "0.0.0.0",
            wsPort: getIntEnv("WS_PORT", 8081),
            timezone: os:getEnv("TZ_DEFAULT") ?: "Asia/Colombo"
        },
        database: {
            host: os:getEnv("PG_HOST") ?: "localhost",
            port: getIntEnv("PG_PORT", 5432),
            name: os:getEnv("PG_DB") ?: "climatedesk",
            username: os:getEnv("PG_USER") ?: "climatedesk",
            password: os:getEnv("PG_PASSWORD") ?: "climatedesk",
            maxPoolSize: getIntEnv("PG_MAX_POOL_SIZE", 10),
            connectionTimeout: getIntEnv("PG_CONNECTION_TIMEOUT", 30000),
            autoMigrate: getBoolEnv("AUTO_MIGRATE", true)
        },
        security: {
            oidcIssuerUrl: os:getEnv("OIDC_ISSUER_URL") ?: "",
            oidcJwksUrl: os:getEnv("OIDC_JWKS_URL") ?: "",
            oidcAudience: os:getEnv("OIDC_AUDIENCE") ?: "climatedesk",
            oidcClientId: os:getEnv("OIDC_CLIENT_ID") ?: "",
            oidcClientSecret: os:getEnv("OIDC_CLIENT_SECRET") ?: "",
            devBypassAuth: getBoolEnv("DEV_BYPASS_AUTH", true)
        },
        features: {
            smsEnabled: getBoolEnv("FEATURE_SMS", false),
            telegramEnabled: getBoolEnv("FEATURE_TELEGRAM", true),
            ivrStubEnabled: getBoolEnv("FEATURE_IVR_STUB", true),
            dryrunEnabled: getBoolEnv("DRYRUN_ENABLED", true),
            rateLimitEnabled: getBoolEnv("RATE_LIMIT_ENABLED", true)
        },
        providers: {
            twilio: {
                accountSid: os:getEnv("TWILIO_ACCOUNT_SID") ?: "",
                authToken: os:getEnv("TWILIO_AUTH_TOKEN") ?: "",
                fromNumber: os:getEnv("TWILIO_FROM") ?: ""
            },
            telegram: {
                botToken: os:getEnv("TELEGRAM_BOT_TOKEN") ?: ""
            }
        },
        scoring: {
            weights: {
                weightType: getDecimalEnv("WEIGHT_TYPE", 0.3d),
                weightProbability: getDecimalEnv("WEIGHT_PROBABILITY", 0.2d),
                weightIntensity: getDecimalEnv("WEIGHT_INTENSITY", 0.25d),
                weightPopulation: getDecimalEnv("WEIGHT_POPULATION", 0.15d),
                weightTrend: getDecimalEnv("WEIGHT_TREND", 0.1d),
                weightDecay: getDecimalEnv("WEIGHT_DECAY", 0.05d)
            },
            thresholds: {
                advisoryMin: getIntEnv("ADVISORY_MIN", 0),
                watchMin: getIntEnv("WATCH_MIN", 40),
                warningMin: getIntEnv("WARNING_MIN", 70)
            }
        },
        scheduling: {
            ingestIntervalMinutes: getIntEnv("INGEST_INTERVAL", 5),
            housekeepingIntervalMinutes: getIntEnv("HOUSEKEEPING_INTERVAL", 60),
            weatherFetchIntervalMinutes: getIntEnv("WEATHER_FETCH_INTERVAL", 15),
            aqiFetchIntervalMinutes: getIntEnv("AQI_FETCH_INTERVAL", 30)
        },
        messaging: {
            smsMaxLength: getIntEnv("SMS_MAX_LENGTH", 320),
            telegramMaxLength: getIntEnv("TELEGRAM_MAX_LENGTH", 4096),
            quietHoursStart: getIntEnv("QUIET_HOURS_START", 22),
            quietHoursEnd: getIntEnv("QUIET_HOURS_END", 6),
            maxRetries: getIntEnv("MAX_RETRIES", 3),
            retryDelaySeconds: getIntEnv("RETRY_DELAY_SECONDS", 30)
        },
        logging: {
            level: os:getEnv("LOG_LEVEL") ?: "INFO",
            format: os:getEnv("LOG_FORMAT") ?: "json",
            includeLocation: getBoolEnv("LOG_INCLUDE_LOCATION", false)
        },
        geospatial: {
            geohashPrecision: getIntEnv("GEOHASH_PRECISION", 6),
            maxDistanceKm: getDecimalEnv("MAX_DISTANCE_KM", 50.0d)
        },
        deduplication: {
            timeBucketMinutes: getIntEnv("DEDUP_TIME_BUCKET_MINUTES", 30),
            textSimilarityThreshold: getDecimalEnv("TEXT_SIMILARITY_THRESHOLD", 0.8d)
        }
    };
}

// Get configuration instance
public function getConfig() returns Config {
    return appConfig;
}

// Update configuration (for runtime changes)
public function updateConfig(Config newConfig) {
    appConfig = newConfig;
}

// Environment variable helpers
function getIntEnv(string key, int defaultValue) returns int {
    string? value = os:getEnv(key);
    if value is string {
        int|error parsed = 'int:fromString(value);
        return parsed is int ? parsed : defaultValue;
    }
    return defaultValue;
}

function getBoolEnv(string key, boolean defaultValue) returns boolean {
    string? value = os:getEnv(key);
    if value is string {
        boolean|error parsed = 'boolean:fromString(value);
        return parsed is boolean ? parsed : defaultValue;
    }
    return defaultValue;
}

function getDecimalEnv(string key, decimal defaultValue) returns decimal {
    string? value = os:getEnv(key);
    if value is string {
        decimal|error parsed = decimal:fromString(value);
        return parsed is decimal ? parsed : defaultValue;
    }
    return defaultValue;
}

// Validate configuration
public function validateConfiguration(Config config) returns string[] {
    string[] errors = [];
    
    // Validate server configuration
    if config.server.port < 1 || config.server.port > 65535 {
        errors.push("Invalid server port");
    }
    
    if config.server.wsPort < 1 || config.server.wsPort > 65535 {
        errors.push("Invalid WebSocket port");
    }
    
    // Validate database configuration
    if config.database.host.length() == 0 {
        errors.push("Database host is required");
    }
    
    if config.database.name.length() == 0 {
        errors.push("Database name is required");
    }
    
    if config.database.maxPoolSize < 1 {
        errors.push("Database max pool size must be positive");
    }
    
    // Validate security configuration
    if !config.security.devBypassAuth {
        if config.security.oidcIssuerUrl.length() == 0 {
            errors.push("OIDC issuer URL is required when auth is enabled");
        }
        
        if config.security.oidcJwksUrl.length() == 0 {
            errors.push("OIDC JWKS URL is required when auth is enabled");
        }
    }
    
    // Validate provider configuration
    if config.features.smsEnabled {
        if config.providers.twilio.accountSid.length() == 0 {
            errors.push("Twilio account SID is required when SMS is enabled");
        }
        
        if config.providers.twilio.authToken.length() == 0 {
            errors.push("Twilio auth token is required when SMS is enabled");
        }
    }
    
    if config.features.telegramEnabled {
        if config.providers.telegram.botToken.length() == 0 {
            errors.push("Telegram bot token is required when Telegram is enabled");
        }
    }
    
    // Validate scoring configuration
    string[] scoringErrors = validateSeverityConfig(config.scoring.weights, config.scoring.thresholds);
    errors.push(...scoringErrors);
    
    // Validate scheduling intervals
    if config.scheduling.ingestIntervalMinutes < 1 {
        errors.push("Ingest interval must be at least 1 minute");
    }
    
    if config.scheduling.housekeepingIntervalMinutes < 1 {
        errors.push("Housekeeping interval must be at least 1 minute");
    }
    
    // Validate messaging configuration
    if config.messaging.smsMaxLength < 50 || config.messaging.smsMaxLength > 1600 {
        errors.push("SMS max length should be between 50 and 1600 characters");
    }
    
    if config.messaging.quietHoursStart < 0 || config.messaging.quietHoursStart > 23 {
        errors.push("Quiet hours start must be between 0 and 23");
    }
    
    if config.messaging.quietHoursEnd < 0 || config.messaging.quietHoursEnd > 23 {
        errors.push("Quiet hours end must be between 0 and 23");
    }
    
    // Validate geospatial configuration
    if config.geospatial.geohashPrecision < 1 || config.geospatial.geohashPrecision > 12 {
        errors.push("Geohash precision should be between 1 and 12");
    }
    
    if config.geospatial.maxDistanceKm <= 0.0d {
        errors.push("Max distance must be positive");
    }
    
    // Validate deduplication configuration
    if config.deduplication.timeBucketMinutes < 1 {
        errors.push("Time bucket minutes must be positive");
    }
    
    if config.deduplication.textSimilarityThreshold < 0.0d || config.deduplication.textSimilarityThreshold > 1.0d {
        errors.push("Text similarity threshold must be between 0.0 and 1.0");
    }
    
    return errors;
}

// Check if feature is enabled
public function isFeatureEnabled(string featureName) returns boolean {
    match featureName {
        "sms" => {
            return appConfig.features.smsEnabled;
        }
        "telegram" => {
            return appConfig.features.telegramEnabled;
        }
        "ivr" => {
            return appConfig.features.ivrStubEnabled;
        }
        "dryrun" => {
            return appConfig.features.dryrunEnabled;
        }
        "rateLimit" => {
            return appConfig.features.rateLimitEnabled;
        }
        _ => {
            return false;
        }
    }
}

// Get database connection string
public function getDatabaseConnectionString() returns string {
    DatabaseConfig db = appConfig.database;
    return string `postgresql://${db.username}:${db.password}@${db.host}:${db.port}/${db.name}`;
}

// Check if in development mode
public function isDevelopmentMode() returns boolean {
    return appConfig.security.devBypassAuth;
}

// Get application metadata
public function getApplicationMetadata() returns record {|string 'version; string name; string env;|} {
    return {
        'version: "0.1.0",
        name: "ClimateDesk",
        env: isDevelopmentMode() ? "development" : "production"
    };
}

// Get quiet hours status
public function isQuietHours() returns boolean {
    // This is a simplified implementation
    // In production, use proper timezone handling
    int currentHour = 12; // Placeholder - get actual local hour
    
    int startHour = appConfig.messaging.quietHoursStart;
    int endHour = appConfig.messaging.quietHoursEnd;
    
    if startHour <= endHour {
        return currentHour >= startHour && currentHour < endHour;
    } else {
        // Quiet hours span midnight
        return currentHour >= startHour || currentHour < endHour;
    }
}

// Configuration update notification
public type ConfigUpdateEvent record {|
    string section;
    string key;
    string oldValue;
    string newValue;
    time:Utc timestamp;
|};

// Export configuration as JSON (for debugging/documentation)
public function exportConfigurationAsJson() returns json {
    // Note: This should exclude sensitive information like passwords/tokens
    return {
        server: {
            host: appConfig.server.host,
            port: appConfig.server.port,
            wsHost: appConfig.server.wsHost,
            wsPort: appConfig.server.wsPort,
            timezone: appConfig.server.timezone
        },
        features: appConfig.features,
        scoring: appConfig.scoring,
        scheduling: appConfig.scheduling,
        messaging: {
            smsMaxLength: appConfig.messaging.smsMaxLength,
            telegramMaxLength: appConfig.messaging.telegramMaxLength,
            quietHoursStart: appConfig.messaging.quietHoursStart,
            quietHoursEnd: appConfig.messaging.quietHoursEnd,
            maxRetries: appConfig.messaging.maxRetries,
            retryDelaySeconds: appConfig.messaging.retryDelaySeconds
        },
        geospatial: appConfig.geospatial,
        deduplication: appConfig.deduplication
    };
}
