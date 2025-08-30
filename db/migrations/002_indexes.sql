-- ClimateDesk Database Indexes
-- Migration 002: Performance indexes

-- Primary lookup indexes for alerts
CREATE INDEX idx_alerts_signature ON alerts(signature);
CREATE INDEX idx_alerts_area_level_issued ON alerts(area_id, level, issued_at DESC);
CREATE INDEX idx_alerts_type_issued ON alerts(type, issued_at DESC);
CREATE INDEX idx_alerts_level_issued ON alerts(level, issued_at DESC);
CREATE INDEX idx_alerts_expires_at ON alerts(expires_at) WHERE expires_at IS NOT NULL;
CREATE INDEX idx_alerts_active ON alerts(issued_at, expires_at) WHERE expires_at IS NULL OR expires_at > now();

-- Source events indexes for ingestion and analysis  
CREATE INDEX idx_source_events_type_started ON source_events(type, started_at DESC);
CREATE INDEX idx_source_events_source_started ON source_events(source, started_at DESC);
CREATE INDEX idx_source_events_area_started ON source_events(area_id, started_at DESC) WHERE area_id IS NOT NULL;
CREATE INDEX idx_source_events_location ON source_events(lat, lon) WHERE lat IS NOT NULL AND lon IS NOT NULL;
CREATE INDEX idx_source_events_processed ON source_events(processed_at DESC);

-- Deliveries tracking indexes
CREATE INDEX idx_deliveries_alert_id ON deliveries(alert_id);
CREATE INDEX idx_deliveries_channel_created ON deliveries(channel, created_at DESC);
CREATE INDEX idx_deliveries_status ON deliveries(channel, sent, delivered, failed);
CREATE INDEX idx_deliveries_incomplete ON deliveries(created_at) WHERE completed_at IS NULL;

-- Subscriptions lookup indexes
CREATE INDEX idx_subscriptions_area_id ON subscriptions(area_id) WHERE active = true;
CREATE INDEX idx_subscriptions_channel_address ON subscriptions(channel, address) WHERE active = true;
CREATE INDEX idx_subscriptions_active_types ON subscriptions(area_id, active) WHERE active = true;

-- Ingest state tracking
CREATE INDEX idx_ingest_state_last_run ON ingest_state(last_run DESC);
CREATE INDEX idx_ingest_state_errors ON ingest_state(error_count DESC, last_run DESC) WHERE error_count > 0;

-- User management indexes
CREATE INDEX idx_users_email ON users(email) WHERE active = true;
CREATE INDEX idx_users_role ON users(role) WHERE active = true;
CREATE INDEX idx_users_last_login ON users(last_login DESC) WHERE active = true;

-- Alert history for auditing
CREATE INDEX idx_alert_history_alert_id_changed ON alert_history(alert_id, changed_at DESC);
CREATE INDEX idx_alert_history_change_type ON alert_history(change_type, changed_at DESC);
CREATE INDEX idx_alert_history_changed_by ON alert_history(changed_by, changed_at DESC) WHERE changed_by IS NOT NULL;

-- System config lookup
CREATE INDEX idx_system_config_updated ON system_config(updated_at DESC);

-- Geospatial indexes for location-based queries
-- Note: PostGIS would be ideal here, but using basic indexes for simplicity
CREATE INDEX idx_areas_location ON areas(center_lat, center_lon);

-- Composite indexes for common query patterns
CREATE INDEX idx_alerts_area_type_level_issued ON alerts(area_id, type, level, issued_at DESC);
CREATE INDEX idx_source_events_area_type_started ON source_events(area_id, type, started_at DESC) WHERE area_id IS NOT NULL;
CREATE INDEX idx_deliveries_alert_channel_status ON deliveries(alert_id, channel, completed_at);

-- Partial indexes for active/current data
CREATE INDEX idx_alerts_current ON alerts(area_id, level, score DESC, issued_at DESC) 
    WHERE expires_at IS NULL OR expires_at > now();
    
CREATE INDEX idx_subscriptions_active_notifications ON subscriptions(area_id, channel, min_level, types)
    WHERE active = true;

-- Text search indexes for alert content
CREATE INDEX idx_alerts_headline_en_text ON alerts USING gin(to_tsvector('english', headline_en));
CREATE INDEX idx_alerts_advice_en_text ON alerts USING gin(to_tsvector('english', advice_en));
CREATE INDEX idx_source_events_raw_text ON source_events USING gin(to_tsvector('english', raw_text)) 
    WHERE raw_text IS NOT NULL;

-- JSONB indexes for structured data
CREATE INDEX idx_alerts_sources_gin ON alerts USING gin(sources);
CREATE INDEX idx_alerts_factor_breakdown_gin ON alerts USING gin(factor_breakdown);
CREATE INDEX idx_source_events_raw_data_gin ON source_events USING gin(raw_data) 
    WHERE raw_data IS NOT NULL;
CREATE INDEX idx_ingest_state_metadata_gin ON ingest_state USING gin(metadata);

-- Unique partial indexes to prevent duplicate active subscriptions
CREATE UNIQUE INDEX idx_subscriptions_unique_active 
    ON subscriptions(channel, address, area_id) 
    WHERE active = true;

-- Performance indexes for time-based cleanup queries
CREATE INDEX idx_alerts_cleanup ON alerts(issued_at) WHERE expires_at < now();
CREATE INDEX idx_source_events_cleanup ON source_events(created_at);
CREATE INDEX idx_deliveries_cleanup ON deliveries(created_at) WHERE completed_at IS NOT NULL;
CREATE INDEX idx_alert_history_cleanup ON alert_history(changed_at);

-- Statistics for query optimization
ANALYZE areas;
ANALYZE alerts;
ANALYZE source_events;
ANALYZE deliveries;
ANALYZE subscriptions;
ANALYZE ingest_state;
ANALYZE users;
ANALYZE alert_history;
ANALYZE system_config;

-- Comments for index documentation
COMMENT ON INDEX idx_alerts_signature IS 'Primary deduplication lookup index';
COMMENT ON INDEX idx_alerts_area_level_issued IS 'Main alert query index by area and severity';
COMMENT ON INDEX idx_alerts_current IS 'Active alerts index for dashboard queries';
COMMENT ON INDEX idx_source_events_type_started IS 'Source event chronological lookup';
COMMENT ON INDEX idx_deliveries_alert_id IS 'Delivery tracking by alert';
COMMENT ON INDEX idx_subscriptions_area_id IS 'Notification recipient lookup by area';
COMMENT ON INDEX idx_alerts_headline_en_text IS 'Full-text search on English headlines';
COMMENT ON INDEX idx_alerts_sources_gin IS 'Source attribution queries on alerts';
COMMENT ON INDEX idx_subscriptions_unique_active IS 'Prevent duplicate active subscriptions';

-- Create materialized view for dashboard statistics (optional optimization)
CREATE MATERIALIZED VIEW alert_stats AS
SELECT 
    area_id,
    type,
    level,
    COUNT(*) as alert_count,
    AVG(score) as avg_score,
    MAX(issued_at) as latest_alert,
    COUNT(CASE WHEN expires_at IS NULL OR expires_at > now() THEN 1 END) as active_count
FROM alerts
WHERE issued_at > now() - INTERVAL '24 hours'
GROUP BY area_id, type, level;

CREATE UNIQUE INDEX idx_alert_stats_area_type_level ON alert_stats(area_id, type, level);

COMMENT ON MATERIALIZED VIEW alert_stats IS 'Pre-computed alert statistics for dashboard performance';

-- Refresh function for the materialized view
CREATE OR REPLACE FUNCTION refresh_alert_stats()
RETURNS void AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY alert_stats;
END;
$$ LANGUAGE plpgsql;
