// Main ClimateDesk application entry point
import ballerina/log;
import ballerina/lang.runtime;
import ballerina/os;

public function main() returns error? {
    log:printInfo("Starting ClimateDesk application...");
    
    // Load configuration
    Config config = getConfig();
    log:printInfo(string `Configuration loaded for environment: ${config.environment}`);
    
    // Initialize database
    check initDatabase();
    log:printInfo("Database initialized successfully");
    
    // Initialize notification services
    check initNotificationService();
    log:printInfo("Notification services initialized");
    
    // Start ingestion pipeline
    check startIngestionPipeline();
    log:printInfo("Data ingestion pipeline started");
    
    // The REST and WebSocket services are started automatically via listeners
    log:printInfo(string `REST API listening on port ${config.server.port}`);
    log:printInfo(string `WebSocket streaming on port ${config.websocket.port}`);
    
    // Print startup summary
    printStartupSummary(config);
    
    // Keep the application running
    log:printInfo("ClimateDesk is ready and operational");
    
    // Wait for shutdown signal
    waitForShutdown();
}

// Print startup summary
function printStartupSummary(Config config) {
    log:printInfo("=== ClimateDesk Startup Summary ===");
    log:printInfo(string `Environment: ${config.environment}`);
    log:printInfo(string `REST API: http://localhost:${config.server.port}/v1`);
    log:printInfo(string `WebSocket: ws://localhost:${config.websocket.port}/v1/stream`);
    log:printInfo(string `Database: ${config.database.host}:${config.database.port}/${config.database.name}`);
    
    log:printInfo("=== Features Enabled ===");
    log:printInfo(string `SMS Notifications: ${config.features.smsNotifications}`);
    log:printInfo(string `Telegram Bot: ${config.features.telegramNotifications}`);
    log:printInfo(string `IVR Calls: ${config.features.ivrNotifications}`);
    log:printInfo(string `Data Ingestion: ${config.features.dataIngestion}`);
    log:printInfo(string `Public Reports: ${config.features.publicReports}`);
    log:printInfo(string `Test Endpoints: ${config.features.testEndpoints}`);
    
    if config.dryrun.enabled {
        log:printInfo(string `Dry Run Mode: Every ${config.dryrun.intervalMinutes} minutes`);
    }
    
    log:printInfo("=== Authentication ===");
    if config.auth.oidc.enabled {
        log:printInfo(string `OIDC Provider: ${config.auth.oidc.issuer}`);
    } else {
        log:printInfo("Authentication: Disabled (Development Mode)");
    }
    
    log:printInfo("=====================================");
}

// Wait for shutdown signal
function waitForShutdown() {
    // Register shutdown hook
    runtime:onGracefulStop(function() {
        log:printInfo("Received shutdown signal, cleaning up...");
        
        // Stop ingestion pipeline
        error? stopResult = stopIngestionPipeline();
        if stopResult is error {
            log:printError("Error stopping ingestion pipeline", stopResult);
        }
        
        // Close database connection
        error? dbResult = closeDatabase();
        if dbResult is error {
            log:printError("Error closing database connection", dbResult);
        }
        
        log:printInfo("ClimateDesk shutdown completed");
    });
    
    // Keep main thread alive
    while true {
        runtime:sleep(1.0);
    }
}
