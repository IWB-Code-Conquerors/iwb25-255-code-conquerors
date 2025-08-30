// Database client and repository functions
import ballerina/sql;
import ballerinax/postgresql;
import ballerina/time;
import ballerina/log;
import ballerina/uuid;

// Database client
postgresql:Client? dbClient = ();

// Initialize database connection
public function initDatabase() returns error? {
    Config config = getConfig();
    
    dbClient = check new(
        host = config.database.host,
        port = config.database.port,
        database = config.database.name,
        username = config.database.username,
        password = config.database.password,
        connectionPool = {maxOpenConnections: config.database.maxPoolSize}
    );
    
    log:printInfo("Database connection established");
    
    // Run migrations if enabled
    if config.database.autoMigrate {
        check runMigrations();
    }
}

// Get database client
function getDbClient() returns postgresql:Client|error {
    if dbClient is () {
        return error("Database not initialized");
    }
    return dbClient;
}

// Close database connection
public function closeDatabase() returns error? {
    if dbClient is postgresql:Client {
        check dbClient.close();
        log:printInfo("Database connection closed");
    }
}

// Run database migrations
function runMigrations() returns error? {
    postgresql:Client db = check getDbClient();
    
    // Check if migrations table exists
    sql:ParameterizedQuery query = `
        SELECT EXISTS (
            SELECT FROM information_schema.tables 
            WHERE table_schema = 'public' 
            AND table_name = 'schema_migrations'
        )
    `;
    
    boolean|sql:Error tableExists = db->queryRow(query);
    
    if tableExists is sql:Error || !tableExists {
        // Create migrations table
        sql:ParameterizedQuery createTable = `
            CREATE TABLE schema_migrations (
                version VARCHAR(255) PRIMARY KEY,
                applied_at TIMESTAMPTZ DEFAULT now()
            )
        `;
        _ = check db->execute(createTable);
    }
    
    // List of migrations to apply
    string[] migrations = ["001_init.sql", "002_indexes.sql"];
    
    foreach string migration in migrations {
        // Check if migration already applied
        sql:ParameterizedQuery checkQuery = `
            SELECT COUNT(*) FROM schema_migrations WHERE version = ${migration}
        `;
        
        int|sql:Error count = db->queryRow(checkQuery);
        if count is sql:Error {
            return count;
        }
        
        if count == 0 {
            log:printInfo(string `Applying migration: ${migration}`);
            
            // Read and execute migration file
            // Note: In production, migrations should be embedded or loaded from known location
            // This is a simplified implementation
            string migrationSql = check readMigrationFile(migration);
            
            sql:ParameterizedQuery migrationQuery = sql:queryConcat(...migrationSql.split(";").map(stmt => sql:createParameterizedQuery(stmt)));
            _ = check db->execute(migrationQuery);
            
            // Mark migration as applied
            sql:ParameterizedQuery markApplied = `
                INSERT INTO schema_migrations (version) VALUES (${migration})
            `;
            _ = check db->execute(markApplied);
            
            log:printInfo(string `Migration applied: ${migration}`);
        }
    }
    
    log:printInfo("All migrations applied successfully");
}

// Read migration file (simplified - in production, embed migrations)
function readMigrationFile(string filename) returns string|error {
    // This is a placeholder - in production, migrations should be embedded
    return "-- Migration placeholder";
}

// Health check
public function checkDatabaseHealth() returns boolean {
    postgresql:Client|error db = getDbClient();
    if db is error {
        return false;
    }
    
    sql:ParameterizedQuery query = `SELECT 1`;
    int|sql:Error result = db->queryRow(query);
    
    return result is int;
}

// Area repository functions
public function insertArea(Area area) returns error? {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        INSERT INTO areas (id, name, center_lat, center_lon, population, created_at, updated_at)
        VALUES (${area.id}, ${area.name}, ${area.centerLat}, ${area.centerLon}, ${area.population}, 
                ${time:utcNow()}, ${time:utcNow()})
        ON CONFLICT (id) DO UPDATE SET
            name = EXCLUDED.name,
            center_lat = EXCLUDED.center_lat,
            center_lon = EXCLUDED.center_lon,
            population = EXCLUDED.population,
            updated_at = EXCLUDED.updated_at
    `;
    
    _ = check db->execute(query);
}

public function getAreaById(string areaId) returns Area|error? {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        SELECT id, name, center_lat, center_lon, population, created_at, updated_at
        FROM areas WHERE id = ${areaId}
    `;
    
    Area|sql:Error result = db->queryRow(query);
    if result is sql:NoRowsError {
        return ();
    }
    
    return result;
}

public function getAllAreas(int 'limit = 50, int offset = 0) returns Area[]|error {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        SELECT id, name, center_lat, center_lon, population, created_at, updated_at
        FROM areas 
        ORDER BY name
        LIMIT ${'limit} OFFSET ${offset}
    `;
    
    stream<Area, sql:Error?> resultStream = db->query(query);
    
    Area[] areas = [];
    check from Area area in resultStream
        do {
            areas.push(area);
        };
    
    return areas;
}

public function getAreaCount() returns int|error {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `SELECT COUNT(*) FROM areas`;
    
    return db->queryRow(query);
}

// Alert repository functions
public function insertAlert(Alert alert) returns error? {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        INSERT INTO alerts (
            id, area_id, type, level, score, 
            headline_en, headline_si, headline_ta,
            advice_en, advice_si, advice_ta,
            issued_at, expires_at, signature, sources, factor_breakdown,
            created_at, updated_at
        ) VALUES (
            ${alert.id}, ${alert.areaId}, ${alert.alertType}, ${alert.level}, ${alert.score},
            ${alert.headlines.en}, ${alert.headlines.si}, ${alert.headlines.ta},
            ${alert.advice.en}, ${alert.advice.si}, ${alert.advice.ta},
            ${alert.issuedAt}, ${alert.expiresAt}, ${alert.signature}, 
            ${alert.sources.toJsonString()}, ${alert.factorBreakdown.toJsonString()},
            ${alert.createdAt}, ${alert.updatedAt}
        )
        ON CONFLICT (signature) DO UPDATE SET
            level = EXCLUDED.level,
            score = EXCLUDED.score,
            headline_en = EXCLUDED.headline_en,
            headline_si = EXCLUDED.headline_si,
            headline_ta = EXCLUDED.headline_ta,
            advice_en = EXCLUDED.advice_en,
            advice_si = EXCLUDED.advice_si,
            advice_ta = EXCLUDED.advice_ta,
            expires_at = EXCLUDED.expires_at,
            sources = EXCLUDED.sources,
            factor_breakdown = EXCLUDED.factor_breakdown,
            updated_at = EXCLUDED.updated_at
    `;
    
    _ = check db->execute(query);
}

public function getAlertById(string alertId) returns Alert|error? {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        SELECT id, area_id, type, level, score,
               headline_en, headline_si, headline_ta,
               advice_en, advice_si, advice_ta,
               issued_at, expires_at, signature, sources, factor_breakdown,
               created_at, updated_at
        FROM alerts WHERE id = ${alertId}
    `;
    
    record {}|sql:Error result = db->queryRow(query);
    if result is sql:NoRowsError {
        return ();
    }
    
    if result is error {
        return result;
    }
    
    return mapRowToAlert(result);
}

public function getAlerts(AlertQueryParams params) returns Alert[]|error {
    postgresql:Client db = check getDbClient();
    
    // Build dynamic query
    string whereClause = "WHERE 1=1";
    sql:Value[] queryParams = [];
    
    if params.areaId is string {
        whereClause += " AND area_id = ?";
        queryParams.push(params.areaId);
    }
    
    if params.since is time:Utc {
        whereClause += " AND issued_at >= ?";
        queryParams.push(params.since);
    }
    
    if params.level is AlertLevel {
        // Level filtering with hierarchy (Warning includes Watch and Advisory)
        match params.level {
            WARNING => {
                whereClause += " AND level IN ('Warning', 'Watch', 'Advisory')";
            }
            WATCH => {
                whereClause += " AND level IN ('Watch', 'Advisory')";
            }
            ADVISORY => {
                whereClause += " AND level = 'Advisory'";
            }
        }
    }
    
    if params.alertType is AlertType {
        whereClause += " AND type = ?";
        queryParams.push(params.alertType);
    }
    
    string queryStr = string `
        SELECT id, area_id, type, level, score,
               headline_en, headline_si, headline_ta,
               advice_en, advice_si, advice_ta,
               issued_at, expires_at, signature, sources, factor_breakdown,
               created_at, updated_at
        FROM alerts 
        ${whereClause}
        ORDER BY score DESC, issued_at DESC
        LIMIT ? OFFSET ?
    `;
    
    queryParams.push(params.'limit);
    queryParams.push(params.offset);
    
    sql:ParameterizedQuery query = sql:createParameterizedQuery(queryStr, ...queryParams);
    
    stream<record {}, sql:Error?> resultStream = db->query(query);
    
    Alert[] alerts = [];
    check from record {} row in resultStream
        do {
            Alert alert = check mapRowToAlert(row);
            alerts.push(alert);
        };
    
    return alerts;
}

public function getAlertCount(AlertQueryParams params) returns int|error {
    postgresql:Client db = check getDbClient();
    
    // Build dynamic count query
    string whereClause = "WHERE 1=1";
    sql:Value[] queryParams = [];
    
    if params.areaId is string {
        whereClause += " AND area_id = ?";
        queryParams.push(params.areaId);
    }
    
    if params.since is time:Utc {
        whereClause += " AND issued_at >= ?";
        queryParams.push(params.since);
    }
    
    if params.level is AlertLevel {
        match params.level {
            WARNING => {
                whereClause += " AND level IN ('Warning', 'Watch', 'Advisory')";
            }
            WATCH => {
                whereClause += " AND level IN ('Watch', 'Advisory')";
            }
            ADVISORY => {
                whereClause += " AND level = 'Advisory'";
            }
        }
    }
    
    if params.alertType is AlertType {
        whereClause += " AND type = ?";
        queryParams.push(params.alertType);
    }
    
    string queryStr = string `SELECT COUNT(*) FROM alerts ${whereClause}`;
    sql:ParameterizedQuery query = sql:createParameterizedQuery(queryStr, ...queryParams);
    
    return db->queryRow(query);
}

// Helper function to map database row to Alert record
function mapRowToAlert(record {} row) returns Alert|error {
    return {
        id: <string>row["id"],
        areaId: <string>row["area_id"],
        alertType: check AlertType.fromString(<string>row["type"]),
        level: check AlertLevel.fromString(<string>row["level"]),
        score: <int>row["score"],
        headlines: {
            en: <string>row["headline_en"],
            si: <string?>row["headline_si"],
            ta: <string?>row["headline_ta"]
        },
        advice: {
            en: <string>row["advice_en"],
            si: <string?>row["advice_si"],
            ta: <string?>row["advice_ta"]
        },
        issuedAt: <time:Utc>row["issued_at"],
        expiresAt: <time:Utc?>row["expires_at"],
        signature: <string>row["signature"],
        sources: check (<string>row["sources"]).fromJsonString(),
        factorBreakdown: check (<string>row["factor_breakdown"]).fromJsonString(),
        createdAt: <time:Utc>row["created_at"],
        updatedAt: <time:Utc>row["updated_at"]
    };
}

// Source event repository functions
public function insertSourceEvent(SourceEvent event) returns error? {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        INSERT INTO source_events (
            id, source, type, lat, lon, area_id, started_at, ends_at,
            raw_text, severity_hint, probability, raw_data, processed_at, created_at
        ) VALUES (
            ${event.id}, ${event.source}, ${event.eventType}, ${event.lat}, ${event.lon},
            ${event.areaId}, ${event.startedAt}, ${event.endsAt}, ${event.rawText},
            ${event.severityHint}, ${event.probability}, ${event.rawData?.toJsonString()},
            ${event.processedAt}, ${event.createdAt}
        )
    `;
    
    _ = check db->execute(query);
}

// Subscription repository functions
public function getSubscriptionsByArea(string areaId) returns Subscription[]|error {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        SELECT id, channel, address, area_id, lang, active, min_level, types,
               quiet_hours_start, quiet_hours_end, created_at, updated_at
        FROM subscriptions 
        WHERE area_id = ${areaId} AND active = true
    `;
    
    stream<record {}, sql:Error?> resultStream = db->query(query);
    
    Subscription[] subscriptions = [];
    check from record {} row in resultStream
        do {
            Subscription subscription = check mapRowToSubscription(row);
            subscriptions.push(subscription);
        };
    
    return subscriptions;
}

// Helper function to map database row to Subscription record
function mapRowToSubscription(record {} row) returns Subscription|error {
    return {
        id: <string>row["id"],
        channel: check DeliveryChannel.fromString(<string>row["channel"]),
        address: <string>row["address"],
        areaId: <string>row["area_id"],
        lang: <string>row["lang"],
        active: <boolean>row["active"],
        minLevel: check AlertLevel.fromString(<string>row["min_level"]),
        types: check (<string>row["types"]).fromJsonString(),
        quietHoursStart: <int?>row["quiet_hours_start"],
        quietHoursEnd: <int?>row["quiet_hours_end"],
        createdAt: <time:Utc>row["created_at"],
        updatedAt: <time:Utc>row["updated_at"]
    };
}

// Delivery tracking functions
public function insertDelivery(Delivery delivery) returns error? {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        INSERT INTO deliveries (
            id, alert_id, channel, audience_size, sent, delivered, failed,
            error_details, created_at, completed_at
        ) VALUES (
            ${delivery.id}, ${delivery.alertId}, ${delivery.channel}, ${delivery.audienceSize},
            ${delivery.sent}, ${delivery.delivered}, ${delivery.failed},
            ${delivery.errorDetails?.toJsonString()}, ${delivery.createdAt}, ${delivery.completedAt}
        )
    `;
    
    _ = check db->execute(query);
}

public function updateDeliveryStats(string deliveryId, int sent, int delivered, int failed, json? errorDetails = ()) returns error? {
    postgresql:Client db = check getDbClient();
    
    sql:ParameterizedQuery query = `
        UPDATE deliveries 
        SET sent = ${sent}, delivered = ${delivered}, failed = ${failed},
            error_details = ${errorDetails?.toJsonString()}, completed_at = ${time:utcNow()}
        WHERE id = ${deliveryId}
    `;
    
    _ = check db->execute(query);
}

// Ingest state tracking
public function updateIngestState(string key, boolean success, string? error = ()) returns error? {
    postgresql:Client db = check getDbClient();
    
    time:Utc now = time:utcNow();
    
    sql:ParameterizedQuery query = `
        INSERT INTO ingest_state (key, last_run, last_success, last_error, run_count, error_count, updated_at)
        VALUES (${key}, ${now}, ${success ? now : ()}, ${error}, 1, ${success ? 0 : 1}, ${now})
        ON CONFLICT (key) DO UPDATE SET
            last_run = EXCLUDED.last_run,
            last_success = CASE WHEN ${success} THEN EXCLUDED.last_success ELSE ingest_state.last_success END,
            last_error = EXCLUDED.last_error,
            run_count = ingest_state.run_count + 1,
            error_count = ingest_state.error_count + ${success ? 0 : 1},
            updated_at = EXCLUDED.updated_at
    `;
    
    _ = check db->execute(query);
}

// Get system statistics
public function getSystemStats() returns SystemStats|error {
    postgresql:Client db = check getDbClient();
    
    // Get basic counts
    sql:ParameterizedQuery totalAlertsQuery = `SELECT COUNT(*) FROM alerts`;
    int totalAlerts = check db->queryRow(totalAlertsQuery);
    
    sql:ParameterizedQuery activeAlertsQuery = `
        SELECT COUNT(*) FROM alerts 
        WHERE expires_at IS NULL OR expires_at > now()
    `;
    int activeAlerts = check db->queryRow(activeAlertsQuery);
    
    sql:ParameterizedQuery alerts24hQuery = `
        SELECT COUNT(*) FROM alerts 
        WHERE issued_at > now() - INTERVAL '24 hours'
    `;
    int alertsLast24h = check db->queryRow(alerts24hQuery);
    
    sql:ParameterizedQuery totalDeliveriesQuery = `SELECT COUNT(*) FROM deliveries`;
    int totalDeliveries = check db->queryRow(totalDeliveriesQuery);
    
    sql:ParameterizedQuery deliveries24hQuery = `
        SELECT COUNT(*) FROM deliveries 
        WHERE created_at > now() - INTERVAL '24 hours'
    `;
    int deliveriesLast24h = check db->queryRow(deliveries24hQuery);
    
    // Get alerts by level
    sql:ParameterizedQuery levelStatsQuery = `
        SELECT level, COUNT(*) as count
        FROM alerts 
        WHERE expires_at IS NULL OR expires_at > now()
        GROUP BY level
    `;
    
    record {|int advisory = 0; int watch = 0; int warning = 0;|} alertsByLevel = {};
    
    stream<record {}, sql:Error?> levelStream = db->query(levelStatsQuery);
    check from record {} row in levelStream
        do {
            string level = <string>row["level"];
            int count = <int>row["count"];
            
            if level == "Advisory" {
                alertsByLevel.advisory = count;
            } else if level == "Watch" {
                alertsByLevel.watch = count;
            } else if level == "Warning" {
                alertsByLevel.warning = count;
            }
        };
    
    // Get alerts by type
    sql:ParameterizedQuery typeStatsQuery = `
        SELECT type, COUNT(*) as count
        FROM alerts 
        WHERE expires_at IS NULL OR expires_at > now()
        GROUP BY type
    `;
    
    record {|int rain = 0; int flood = 0; int heat = 0; int aqi = 0;|} alertsByType = {};
    
    stream<record {}, sql:Error?> typeStream = db->query(typeStatsQuery);
    check from record {} row in typeStream
        do {
            string alertType = <string>row["type"];
            int count = <int>row["count"];
            
            if alertType == "RAIN" {
                alertsByType.rain = count;
            } else if alertType == "FLOOD" {
                alertsByType.flood = count;
            } else if alertType == "HEAT" {
                alertsByType.heat = count;
            } else if alertType == "AQI" {
                alertsByType.aqi = count;
            }
        };
    
    return {
        totalAlerts: totalAlerts,
        activeAlerts: activeAlerts,
        alertsLast24h: alertsLast24h,
        totalDeliveries: totalDeliveries,
        deliveriesLast24h: deliveriesLast24h,
        alertsByLevel: alertsByLevel,
        alertsByType: alertsByType
    };
}
