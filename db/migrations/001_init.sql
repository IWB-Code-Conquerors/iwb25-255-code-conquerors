-- ClimateDesk Database Schema
-- Migration 001: Initial tables

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Areas table: geographic regions monitored
CREATE TABLE areas (
    id TEXT PRIMARY KEY,                    -- e.g., "LK-CMB-005"
    name TEXT NOT NULL,
    center_lat DOUBLE PRECISION NOT NULL,
    center_lon DOUBLE PRECISION NOT NULL,
    population INTEGER DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Alerts table: processed climate alerts
CREATE TABLE alerts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    area_id TEXT NOT NULL REFERENCES areas(id) ON DELETE CASCADE,
    type TEXT NOT NULL CHECK (type IN ('RAIN','FLOOD','HEAT','AQI')),
    level TEXT NOT NULL CHECK (level IN ('Advisory','Watch','Warning')),
    score INTEGER NOT NULL CHECK (score BETWEEN 0 AND 100),
    headline_en TEXT NOT NULL,
    headline_si TEXT,
    headline_ta TEXT,
    advice_en TEXT NOT NULL,
    advice_si TEXT,
    advice_ta TEXT,
    issued_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ,
    signature TEXT NOT NULL,              -- dedupe key: type+geohash+timeBucket
    sources JSONB NOT NULL DEFAULT '[]',  -- array of source info
    factor_breakdown JSONB NOT NULL,      -- scoring factors breakdown
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE(signature)
);

-- Source events table: raw events from data feeds
CREATE TABLE source_events (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    source TEXT NOT NULL,                 -- feed/sensor identifier
    type TEXT NOT NULL,                   -- raw type before normalization
    lat DOUBLE PRECISION,
    lon DOUBLE PRECISION,
    area_id TEXT REFERENCES areas(id),
    started_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ,
    raw_text TEXT,                        -- original alert text
    severity_hint REAL,                   -- 0.0-1.0 from source
    probability REAL,                     -- 0.0-1.0 confidence
    raw_data JSONB,                       -- full original data
    processed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Deliveries table: message delivery tracking
CREATE TABLE deliveries (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    alert_id UUID NOT NULL REFERENCES alerts(id) ON DELETE CASCADE,
    channel TEXT NOT NULL CHECK (channel IN ('sms','telegram','ivr')),
    audience_size INTEGER DEFAULT 0,      -- number of recipients
    sent INTEGER DEFAULT 0,              -- messages sent
    delivered INTEGER DEFAULT 0,         -- confirmed deliveries
    failed INTEGER DEFAULT 0,            -- failed deliveries
    error_details JSONB,                  -- error information
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    completed_at TIMESTAMPTZ
);

-- Subscriptions table: user notification preferences
CREATE TABLE subscriptions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    channel TEXT NOT NULL CHECK (channel IN ('sms','telegram','ivr')),
    address TEXT NOT NULL,               -- phone number or telegram chat_id
    area_id TEXT NOT NULL REFERENCES areas(id),
    lang TEXT NOT NULL DEFAULT 'en' CHECK (lang IN ('en','si','ta')),
    active BOOLEAN NOT NULL DEFAULT true,
    min_level TEXT DEFAULT 'Advisory' CHECK (min_level IN ('Advisory','Watch','Warning')),
    types TEXT[] DEFAULT ARRAY['RAIN','FLOOD','HEAT','AQI'],
    quiet_hours_start INTEGER CHECK (quiet_hours_start BETWEEN 0 AND 23),
    quiet_hours_end INTEGER CHECK (quiet_hours_end BETWEEN 0 AND 23),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE(channel, address, area_id)
);

-- Ingest state table: track data source processing
CREATE TABLE ingest_state (
    key TEXT PRIMARY KEY,                 -- e.g., 'dryrun:cloudburst', 'weather:api1'
    last_run TIMESTAMPTZ,
    last_success TIMESTAMPTZ,
    last_error TEXT,
    run_count INTEGER DEFAULT 0,
    error_count INTEGER DEFAULT 0,
    metadata JSONB DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Users table: authentication and authorization
CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    email TEXT UNIQUE NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('public','official','ngo')),
    name TEXT,
    organization TEXT,
    active BOOLEAN NOT NULL DEFAULT true,
    last_login TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Alert history table: track alert changes over time
CREATE TABLE alert_history (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    alert_id UUID NOT NULL REFERENCES alerts(id) ON DELETE CASCADE,
    change_type TEXT NOT NULL CHECK (change_type IN ('created','updated','merged','expired')),
    old_data JSONB,
    new_data JSONB,
    changed_by UUID REFERENCES users(id),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- System configuration table
CREATE TABLE system_config (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL,
    description TEXT,
    updated_by UUID REFERENCES users(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Insert default configuration values
INSERT INTO system_config (key, value, description) VALUES
    ('severity_weights', '{"type":0.3,"probability":0.2,"intensity":0.25,"population":0.15,"trend":0.1,"decay":0.05}', 'Severity scoring weights'),
    ('alert_thresholds', '{"advisory":0,"watch":40,"warning":70}', 'Alert level score thresholds'),
    ('dedup_time_bucket_minutes', '30', 'Time bucket size for deduplication in minutes'),
    ('geohash_precision', '6', 'Geohash precision for location-based deduplication'),
    ('text_similarity_threshold', '0.8', 'Text similarity threshold for alert merging'),
    ('quiet_hours_default', '{"start":22,"end":6}', 'Default quiet hours for notifications'),
    ('message_limits', '{"sms":320,"telegram":4096}', 'Maximum message lengths by channel'),
    ('rate_limits', '{"public":100,"authenticated":1000}', 'API rate limits per minute'),
    ('app_version', '0.1.0', 'Application version'),
    ('maintenance_mode', 'false', 'System maintenance mode flag');

-- Functions for automatic timestamp updates
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ language 'plpgsql';

-- Triggers for automatic timestamp updates
CREATE TRIGGER update_areas_updated_at BEFORE UPDATE ON areas 
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_alerts_updated_at BEFORE UPDATE ON alerts 
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_subscriptions_updated_at BEFORE UPDATE ON subscriptions 
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_ingest_state_updated_at BEFORE UPDATE ON ingest_state 
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_users_updated_at BEFORE UPDATE ON users 
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- Function to log alert changes
CREATE OR REPLACE FUNCTION log_alert_changes()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO alert_history (alert_id, change_type, new_data, changed_at)
        VALUES (NEW.id, 'created', to_jsonb(NEW), now());
        RETURN NEW;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO alert_history (alert_id, change_type, old_data, new_data, changed_at)
        VALUES (NEW.id, 'updated', to_jsonb(OLD), to_jsonb(NEW), now());
        RETURN NEW;
    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO alert_history (alert_id, change_type, old_data, changed_at)
        VALUES (OLD.id, 'expired', to_jsonb(OLD), now());
        RETURN OLD;
    END IF;
END;
$$ language 'plpgsql';

-- Trigger for alert change logging
CREATE TRIGGER log_alert_changes_trigger
    AFTER INSERT OR UPDATE OR DELETE ON alerts
    FOR EACH ROW EXECUTE FUNCTION log_alert_changes();

-- Comments for documentation
COMMENT ON TABLE areas IS 'Geographic areas monitored by the system';
COMMENT ON TABLE alerts IS 'Processed climate alerts with severity scoring';
COMMENT ON TABLE source_events IS 'Raw events from data feeds before processing';
COMMENT ON TABLE deliveries IS 'Message delivery tracking and statistics';
COMMENT ON TABLE subscriptions IS 'User notification preferences and settings';
COMMENT ON TABLE ingest_state IS 'Data source processing state and metadata';
COMMENT ON TABLE users IS 'User accounts and role-based access control';
COMMENT ON TABLE alert_history IS 'Audit trail of alert changes over time';
COMMENT ON TABLE system_config IS 'System-wide configuration parameters';

COMMENT ON COLUMN alerts.signature IS 'Deduplication key: type:geohash:timeBucket';
COMMENT ON COLUMN alerts.factor_breakdown IS 'JSON object with scoring factors used to calculate severity score';
COMMENT ON COLUMN alerts.sources IS 'Array of source information for data provenance';
COMMENT ON COLUMN source_events.severity_hint IS 'Original severity/intensity from data source (0.0-1.0)';
COMMENT ON COLUMN source_events.probability IS 'Confidence/probability from data source (0.0-1.0)';
COMMENT ON COLUMN subscriptions.address IS 'Phone number for SMS or chat_id for Telegram';
COMMENT ON COLUMN subscriptions.types IS 'Array of alert types user wants to receive';

-- Grant permissions
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO climatedesk;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO climatedesk;
