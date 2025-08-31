// Data ingestion pipeline for ClimateDesk
import ballerina/log;
import ballerina/time;
import ballerina/uuid;
import ballerina/task;

// Pipeline state
map<IngestJobState> jobStates = {};

// Main ingestion pipeline coordinator
public function startIngestionPipeline() returns error? {
    Config config = getConfig();
    
    if !config.features.dataIngestion {
        log:printInfo("Data ingestion disabled by configuration");
        return;
    }
    
    log:printInfo("Starting data ingestion pipeline");
    
    // Schedule dry run loader if enabled
    if config.dryrun.enabled {
        _ = check task:scheduleJobRecurByFrequency(new DryRunJob(), config.dryrun.intervalMinutes * 60.0);
        log:printInfo(string `Dry run loader scheduled every ${config.dryrun.intervalMinutes} minutes`);
    }
    
    // Schedule HTTP feed polling if enabled
    if config.features.httpFeeds {
        _ = check task:scheduleJobRecurByFrequency(new HttpFeedJob(), config.feeds.pollIntervalMinutes * 60.0);
        log:printInfo(string `HTTP feed polling scheduled every ${config.feeds.pollIntervalMinutes} minutes`);
    }
    
    // Schedule cleanup job
    _ = check task:scheduleJobRecurByFrequency(new CleanupJob(), 3600.0); // Every hour
    log:printInfo("Data cleanup job scheduled every hour");
    
    return ();
}

// Stop ingestion pipeline
public function stopIngestionPipeline() returns error? {
    log:printInfo("Stopping data ingestion pipeline");
    
    // In a more sophisticated implementation, we would track and cancel scheduled tasks
    // For now, just log the stop
    log:printInfo("Data ingestion pipeline stopped");
    
    return ();
}

// Dry run data loader job
service class DryRunJob {
    *task:Job;
    
    public function execute() {
        string jobId = uuid:createType4AsString();
        log:printInfo(string `Starting dry run data load job: ${jobId}`);
        
        IngestJobState jobState = {
            id: jobId,
            'type: "dryrun",
            status: "running",
            startedAt: time:utcNow(),
            completedAt: (),
            eventsProcessed: 0,
            alertsGenerated: 0,
            errors: []
        };
        
        jobStates[jobId] = jobState;
        
        error? result = loadDryRunData(jobState);
        
        // Update job state
        jobState.completedAt = time:utcNow();
        if result is error {
            jobState.status = "failed";
            jobState.errors.push(result.message());
            log:printError(string `Dry run job ${jobId} failed`, result);
            _ = updateIngestState("dryrun", false, result.message());
        } else {
            jobState.status = "completed";
            log:printInfo(string `Dry run job ${jobId} completed: ${jobState.eventsProcessed} events, ${jobState.alertsGenerated} alerts`);
            _ = updateIngestState("dryrun", true);
        }
    }
}

// HTTP feed polling job
service class HttpFeedJob {
    *task:Job;
    
    public function execute() {
        string jobId = uuid:createType4AsString();
        log:printInfo(string `Starting HTTP feed polling job: ${jobId}`);
        
        IngestJobState jobState = {
            id: jobId,
            'type: "http_feeds",
            status: "running",
            startedAt: time:utcNow(),
            completedAt: (),
            eventsProcessed: 0,
            alertsGenerated: 0,
            errors: []
        };
        
        jobStates[jobId] = jobState;
        
        error? result = pollHttpFeeds(jobState);
        
        // Update job state
        jobState.completedAt = time:utcNow();
        if result is error {
            jobState.status = "failed";
            jobState.errors.push(result.message());
            log:printError(string `HTTP feed job ${jobId} failed`, result);
            _ = updateIngestState("http_feeds", false, result.message());
        } else {
            jobState.status = "completed";
            log:printInfo(string `HTTP feed job ${jobId} completed: ${jobState.eventsProcessed} events, ${jobState.alertsGenerated} alerts`);
            _ = updateIngestState("http_feeds", true);
        }
    }
}

// Data cleanup job
service class CleanupJob {
    *task:Job;
    
    public function execute() {
        string jobId = uuid:createType4AsString();
        log:printInfo(string `Starting data cleanup job: ${jobId}`);
        
        error? result = cleanupOldData();
        
        if result is error {
            log:printError(string `Cleanup job ${jobId} failed`, result);
            _ = updateIngestState("cleanup", false, result.message());
        } else {
            log:printInfo(string `Cleanup job ${jobId} completed`);
            _ = updateIngestState("cleanup", true);
        }
    }
}

// Load dry run data from files
function loadDryRunData(IngestJobState jobState) returns error? {
    Config config = getConfig();
    
    // Load different types of dry run data
    string[] dryRunFiles = [
        "dryrun/cloudburst_rain.json",
        "dryrun/riverswell_flood.csv", 
        "dryrun/smog_aqi.json"
    ];
    
    foreach string fileName in dryRunFiles {
        log:printDebug(string `Loading dry run file: ${fileName}`);
        
        error? result = loadDryRunFile(fileName, jobState);
        if result is error {
            log:printError(string `Failed to load dry run file ${fileName}`, result);
            jobState.errors.push(string `${fileName}: ${result.message()}`);
            continue;
        }
    }
    
    return ();
}

// Load individual dry run file
function loadDryRunFile(string fileName, IngestJobState jobState) returns error? {
    // In a real implementation, this would read the actual files
    // For now, simulate processing events based on file type
    
    if fileName.includes("rain") {
        return processRainData(jobState);
    } else if fileName.includes("flood") {
        return processFloodData(jobState);
    } else if fileName.includes("aqi") {
        return processAQIData(jobState);
    }
    
    return error(string `Unknown data type for file: ${fileName}`);
}

// Process simulated rain data
function processRainData(IngestJobState jobState) returns error? {
    // Simulate rain events for different areas
    string[] testAreas = ["colombo_1", "colombo_2", "colombo_3"];
    
    foreach string areaId in testAreas {
        RawEvent rawEvent = {
            source: "dryrun_rain",
            timestamp: time:utcNow(),
            data: {
                "location": areaId,
                "rainfall_mm": 45.5,
                "intensity": "heavy",
                "duration_minutes": 60
            }
        };
        
        SourceEvent sourceEvent = check mapRawEventToSourceEvent(rawEvent, areaId);
        check insertSourceEvent(sourceEvent);
        
        jobState.eventsProcessed += 1;
        
        // Process through pipeline
        Alert? alert = check processSourceEvent(sourceEvent);
        if alert is Alert {
            jobState.alertsGenerated += 1;
        }
    }
    
    return ();
}

// Process simulated flood data
function processFloodData(IngestJobState jobState) returns error? {
    // Simulate flood events
    string[] testAreas = ["colombo_4", "colombo_5"];
    
    foreach string areaId in testAreas {
        RawEvent rawEvent = {
            source: "dryrun_flood",
            timestamp: time:utcNow(),
            data: {
                "location": areaId,
                "water_level_m": 2.3,
                "risk_level": "moderate",
                "affected_roads": ["Main St", "River Rd"]
            }
        };
        
        SourceEvent sourceEvent = check mapRawEventToSourceEvent(rawEvent, areaId);
        check insertSourceEvent(sourceEvent);
        
        jobState.eventsProcessed += 1;
        
        // Process through pipeline
        Alert? alert = check processSourceEvent(sourceEvent);
        if alert is Alert {
            jobState.alertsGenerated += 1;
        }
    }
    
    return ();
}

// Process simulated AQI data
function processAQIData(IngestJobState jobState) returns error? {
    // Simulate AQI events
    string[] testAreas = ["colombo_1", "colombo_6"];
    
    foreach string areaId in testAreas {
        RawEvent rawEvent = {
            source: "dryrun_aqi",
            timestamp: time:utcNow(),
            data: {
                "location": areaId,
                "aqi": 165,
                "pm25": 85.2,
                "category": "unhealthy"
            }
        };
        
        SourceEvent sourceEvent = check mapRawEventToSourceEvent(rawEvent, areaId);
        check insertSourceEvent(sourceEvent);
        
        jobState.eventsProcessed += 1;
        
        // Process through pipeline
        Alert? alert = check processSourceEvent(sourceEvent);
        if alert is Alert {
            jobState.alertsGenerated += 1;
        }
    }
    
    return ();
}

// Poll external HTTP feeds
function pollHttpFeeds(IngestJobState jobState) returns error? {
    Config config = getConfig();
    
    // This would poll configured HTTP endpoints for weather/hazard data
    // For now, just simulate successful polling
    log:printInfo("Polling HTTP feeds (simulated)");
    
    // Simulate processing some events
    jobState.eventsProcessed = 5;
    jobState.alertsGenerated = 2;
    
    return ();
}

// Map raw event data to structured source event
function mapRawEventToSourceEvent(RawEvent rawEvent, string areaId) returns SourceEvent|error {
    AlertType eventType = RAIN; // Default
    
    // Determine event type from data
    if rawEvent.data.hasKey("rainfall_mm") {
        eventType = RAIN;
    } else if rawEvent.data.hasKey("water_level_m") {
        eventType = FLOOD;
    } else if rawEvent.data.hasKey("aqi") {
        eventType = AQI;
    }
    
    // Extract location coordinates (simplified - in real implementation, would geocode)
    decimal lat = 6.9271; // Colombo default
    decimal lon = 79.8612;
    
    // Extract severity hint
    int? severityHint = ();
    if rawEvent.data.hasKey("intensity") {
        string intensity = rawEvent.data.get("intensity").toString();
        if intensity == "light" {
            severityHint = 1;
        } else if intensity == "moderate" {
            severityHint = 2;
        } else if intensity == "heavy" {
            severityHint = 3;
        }
    }
    
    return {
        id: uuid:createType4AsString(),
        source: rawEvent.source,
        eventType: eventType,
        lat: lat,
        lon: lon,
        areaId: areaId,
        startedAt: rawEvent.timestamp,
        endsAt: (),
        rawText: rawEvent.data.toString(),
        severityHint: severityHint,
        probability: (),
        rawData: rawEvent.data,
        processedAt: (),
        createdAt: time:utcNow()
    };
}

// Process source event through the pipeline
function processSourceEvent(SourceEvent sourceEvent) returns Alert?|error {
    // Normalize the event data
    NormalizedEvent normalizedEvent = check normalizeSourceEvent(sourceEvent);
    
    // Check for duplicates
    boolean isDuplicate = check checkDuplicate(normalizedEvent);
    if isDuplicate {
        log:printDebug(string `Duplicate event detected, skipping: ${sourceEvent.id}`);
        return ();
    }
    
    // Calculate severity score
    SeverityScore severityScore = check calculateSeverityScore(normalizedEvent);
    
    // Determine if alert should be generated
    if severityScore.totalScore < 50 { // Threshold for alert generation
        log:printDebug(string `Event score ${severityScore.totalScore} below alert threshold`);
        return ();
    }
    
    // Generate alert
    Alert alert = check generateAlert(normalizedEvent, severityScore);
    
    // Insert alert into database
    check insertAlert(alert);
    
    // Broadcast alert via WebSocket
    check broadcastAlert(alert);
    
    log:printInfo(string `Alert generated: ${alert.id} (score: ${alert.score})`);
    
    return alert;
}

// Generate alert from normalized event and severity score
function generateAlert(NormalizedEvent event, SeverityScore score) returns Alert|error {
    // Determine alert level based on score
    AlertLevel level = ADVISORY;
    if score.totalScore >= 80 {
        level = WARNING;
    } else if score.totalScore >= 65 {
        level = WATCH;
    }
    
    // Generate headlines and advice
    MultiLanguageText headlines = generateHeadlines(event, level);
    MultiLanguageText advice = generateAdvice(event, level);
    
    // Calculate expiration time
    time:Utc? expiresAt = ();
    match event.eventType {
        RAIN => {
            expiresAt = time:utcAddSeconds(event.startedAt, 4 * 3600); // 4 hours
        }
        FLOOD => {
            expiresAt = time:utcAddSeconds(event.startedAt, 12 * 3600); // 12 hours
        }
        HEAT => {
            expiresAt = time:utcAddSeconds(event.startedAt, 24 * 3600); // 24 hours
        }
        AQI => {
            expiresAt = time:utcAddSeconds(event.startedAt, 8 * 3600); // 8 hours
        }
    }
    
    // Generate signature for deduplication
    string signature = generateAlertSignature(event, level);
    
    return {
        id: uuid:createType4AsString(),
        areaId: event.areaId,
        alertType: event.eventType,
        level: level,
        score: score.totalScore,
        headlines: headlines,
        advice: advice,
        issuedAt: time:utcNow(),
        expiresAt: expiresAt,
        signature: signature,
        sources: [event.source],
        factorBreakdown: score.factors,
        createdAt: time:utcNow(),
        updatedAt: time:utcNow()
    };
}

// Clean up old data
function cleanupOldData() returns error? {
    log:printInfo("Starting data cleanup");
    
    // This would clean up old alerts, events, and logs
    // For now, just log the cleanup
    log:printInfo("Data cleanup completed");
    
    return ();
}

// Get ingestion pipeline status
public function getIngestionStatus() returns IngestStatus {
    IngestJobState[] recentJobs = [];
    
    foreach IngestJobState jobState in jobStates {
        recentJobs.push(jobState);
    }
    
    // Sort by start time, most recent first
    recentJobs.sort(function(IngestJobState a, IngestJobState b) returns int {
        if a.startedAt > b.startedAt {
            return -1;
        } else if a.startedAt < b.startedAt {
            return 1;
        }
        return 0;
    });
    
    // Keep only last 10 jobs
    if recentJobs.length() > 10 {
        recentJobs = recentJobs.slice(0, 10);
    }
    
    return {
        isRunning: true,
        lastRunAt: recentJobs.length() > 0 ? recentJobs[0].startedAt : (),
        recentJobs: recentJobs
    };
}
