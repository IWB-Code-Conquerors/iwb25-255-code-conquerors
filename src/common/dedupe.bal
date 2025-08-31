// Deduplication logic - signature matching and text similarity
import ballerina/lang.'string;
import ballerina/lang.array;
import ballerina/lang.regexp;
import ballerina/regex;
import ballerina/time;

// Deduplication configuration
public type DedupeConfig record {|
    int timeBucketMinutes = 30;
    decimal textSimilarityThreshold = 0.8d;
    int geohashPrecision = 6;
    record {|int official = 10; int sensor = 5; int crowd = 1;|} sourcePriority = {
        official: 10,
        sensor: 5,
        crowd: 1
    };
|};

// Generate deduplication signature
public function generateDedupeSignature(AlertType alertType, decimal lat, decimal lon, time:Utc timestamp, int timeBucketMinutes = 30) returns string {
    string geohash = calculateGeohash(lat, lon, 6);
    
    // Create time bucket (round down to nearest bucket)
    int timestampMinutes = <int>(timestamp[0] / 60);
    int bucket = (timestampMinutes / timeBucketMinutes) * timeBucketMinutes;
    
    return string `${alertType}:${geohash}:${bucket}`;
}

// Check if two events should be deduplicated based on signature
public function shouldDeduplicateBySignature(SourceEvent event1, SourceEvent event2, DedupeConfig config = {}) returns boolean {
    // Both events need coordinates
    if event1.lat is () || event1.lon is () || event2.lat is () || event2.lon is () {
        return false;
    }
    
    // Try to map both to alert types
    AlertType|error type1 = mapToAlertType(event1.eventType);
    AlertType|error type2 = mapToAlertType(event2.eventType);
    
    if type1 is error || type2 is error || type1 != type2 {
        return false;
    }
    
    // Generate signatures
    string sig1 = generateDedupeSignature(type1, <decimal>event1.lat, <decimal>event1.lon, event1.startedAt, config.timeBucketMinutes);
    string sig2 = generateDedupeSignature(type2, <decimal>event2.lat, <decimal>event2.lon, event2.startedAt, config.timeBucketMinutes);
    
    return sig1 == sig2;
}

// Calculate text similarity using Jaccard coefficient
public function calculateTextSimilarity(string text1, string text2) returns decimal {
    if text1.length() == 0 && text2.length() == 0 {
        return 1.0d;
    }
    
    if text1.length() == 0 || text2.length() == 0 {
        return 0.0d;
    }
    
    // Normalize and tokenize
    string[] tokens1 = tokenizeText(text1);
    string[] tokens2 = tokenizeText(text2);
    
    if tokens1.length() == 0 && tokens2.length() == 0 {
        return 1.0d;
    }
    
    if tokens1.length() == 0 || tokens2.length() == 0 {
        return 0.0d;
    }
    
    // Calculate Jaccard coefficient
    string[] intersection = [];
    string[] union = [...tokens1];
    
    foreach string token in tokens2 {
        if tokens1.indexOf(token) != () {
            intersection.push(token);
        }
        if union.indexOf(token) == () {
            union.push(token);
        }
    }
    
    return <decimal>intersection.length() / <decimal>union.length();
}

// Tokenize text for similarity comparison
function tokenizeText(string text) returns string[] {
    // Convert to lowercase and remove punctuation
    string normalized = text.toLowerAscii();
    normalized = regexp:replaceAll(normalized, re `[^\w\s]`, " ");
    normalized = regexp:replaceAll(normalized, re `\s+`, " ").trim();
    
    if normalized.length() == 0 {
        return [];
    }
    
    string[] tokens = regexp:split(normalized, re `\s+`);
    
    // Remove common stop words
    string[] stopWords = ["the", "a", "an", "and", "or", "but", "in", "on", "at", "to", "for", "of", "with", "by", "is", "are", "was", "were", "be", "been", "have", "has", "had", "do", "does", "did", "will", "would", "could", "should"];
    
    string[] filteredTokens = [];
    foreach string token in tokens {
        if token.length() > 2 && stopWords.indexOf(token) == () {
            filteredTokens.push(token);
        }
    }
    
    return filteredTokens;
}

// Check if two events should be deduplicated based on text similarity
public function shouldDeduplicateByTextSimilarity(SourceEvent event1, SourceEvent event2, DedupeConfig config = {}) returns boolean {
    string text1 = event1.rawText ?: "";
    string text2 = event2.rawText ?: "";
    
    if text1.length() < 10 || text2.length() < 10 {
        return false; // Too short to compare meaningfully
    }
    
    decimal similarity = calculateTextSimilarity(text1, text2);
    return similarity >= config.textSimilarityThreshold;
}

// Comprehensive deduplication check
public function shouldDeduplicate(SourceEvent event1, SourceEvent event2, DedupeConfig config = {}) returns boolean {
    return shouldDeduplicateBySignature(event1, event2, config) ||
           shouldDeduplicateByTextSimilarity(event1, event2, config);
}

// Find duplicate events in a collection
public function findDuplicates(SourceEvent[] events, DedupeConfig config = {}) returns SourceEvent[][] {
    SourceEvent[][] duplicateGroups = [];
    boolean[] processed = array:create(events.length(), false);
    
    int i = 0;
    foreach SourceEvent event in events {
        if processed[i] {
            i += 1;
            continue;
        }
        
        SourceEvent[] group = [event];
        processed[i] = true;
        
        // Find all duplicates of this event
        int j = i + 1;
        foreach SourceEvent otherEvent in events[i+1...] {
            if processed[j] {
                j += 1;
                continue;
            }
            
            if shouldDeduplicate(event, otherEvent, config) {
                group.push(otherEvent);
                processed[j] = true;
            }
            j += 1;
        }
        
        duplicateGroups.push(group);
        i += 1;
    }
    
    return duplicateGroups;
}

// Merge duplicate source events
public function mergeDuplicateEvents(SourceEvent[] duplicates, DedupeConfig config = {}) returns SourceEvent {
    if duplicates.length() == 0 {
        panic error("Cannot merge empty array of events");
    }
    
    if duplicates.length() == 1 {
        return duplicates[0];
    }
    
    // Sort by source priority and time
    SourceEvent[] sortedEvents = duplicates.sort(array:ASCENDING, 
        isolated function(SourceEvent event) returns [int, int] {
            int priority = getSourcePriority(event.source, config);
            int timestamp = <int>event.startedAt[0];
            return [-priority, timestamp]; // Negative priority for descending order
        }
    );
    
    SourceEvent primaryEvent = sortedEvents[0];
    
    // Merge data from all events
    SourceEvent mergedEvent = {
        ...primaryEvent,
        id: primaryEvent.id, // Keep primary ID
        source: buildMergedSourceName(sortedEvents),
        rawText: mergeRawText(sortedEvents),
        severityHint: mergeSeverityHints(sortedEvents),
        probability: mergeProbabilities(sortedEvents),
        rawData: mergeRawData(sortedEvents)
    };
    
    return mergedEvent;
}

// Get source priority score
function getSourcePriority(string source, DedupeConfig config) returns int {
    string lowerSource = source.toLowerAscii();
    
    if 'string:includes(lowerSource, "official") || 'string:includes(lowerSource, "government") || 'string:includes(lowerSource, "dmc") {
        return config.sourcePriority.official;
    }
    
    if 'string:includes(lowerSource, "sensor") || 'string:includes(lowerSource, "station") || 'string:includes(lowerSource, "gauge") {
        return config.sourcePriority.sensor;
    }
    
    if 'string:includes(lowerSource, "crowd") || 'string:includes(lowerSource, "report") || 'string:includes(lowerSource, "user") {
        return config.sourcePriority.crowd;
    }
    
    return config.sourcePriority.sensor; // Default to sensor priority
}

// Build merged source name
function buildMergedSourceName(SourceEvent[] events) returns string {
    string[] sources = [];
    
    foreach SourceEvent event in events {
        if sources.indexOf(event.source) == () {
            sources.push(event.source);
        }
    }
    
    if sources.length() == 1 {
        return sources[0];
    }
    
    return string `MERGED[${'string:join(",", ...sources)}]`;
}

// Merge raw text from multiple events
function mergeRawText(SourceEvent[] events) returns string {
    string[] texts = [];
    
    foreach SourceEvent event in events {
        if event.rawText is string && event.rawText.length() > 0 {
            texts.push(event.rawText);
        }
    }
    
    if texts.length() == 0 {
        return "";
    }
    
    if texts.length() == 1 {
        return texts[0];
    }
    
    // Combine unique text snippets
    string[] uniqueTexts = [];
    foreach string text in texts {
        boolean isDuplicate = false;
        foreach string existing in uniqueTexts {
            if calculateTextSimilarity(text, existing) > 0.9d {
                isDuplicate = true;
                break;
            }
        }
        if !isDuplicate {
            uniqueTexts.push(text);
        }
    }
    
    return 'string:join(" | ", ...uniqueTexts);
}

// Merge severity hints (take maximum)
function mergeSeverityHints(SourceEvent[] events) returns decimal? {
    decimal? maxSeverity = ();
    
    foreach SourceEvent event in events {
        if event.severityHint is decimal {
            if maxSeverity is () || event.severityHint > maxSeverity {
                maxSeverity = event.severityHint;
            }
        }
    }
    
    return maxSeverity;
}

// Merge probabilities (weighted average by source priority)
function mergeProbabilities(SourceEvent[] events) returns decimal? {
    decimal totalWeight = 0.0d;
    decimal weightedSum = 0.0d;
    
    foreach SourceEvent event in events {
        if event.probability is decimal {
            decimal weight = <decimal>getSourcePriority(event.source, {});
            weightedSum += event.probability * weight;
            totalWeight += weight;
        }
    }
    
    return totalWeight > 0.0d ? weightedSum / totalWeight : ();
}

// Merge raw data (combine JSON objects)
function mergeRawData(SourceEvent[] events) returns json {
    json mergedData = {};
    
    foreach SourceEvent event in events {
        if event.rawData is json {
            // Simple merge - in production, implement deeper merge logic
            mergedData = {
                ...mergedData,
                [event.source]: event.rawData
            };
        }
    }
    
    return mergedData;
}

// Create dedupe statistics
public type DedupeStats record {|
    int totalEvents;
    int uniqueEvents;
    int duplicateGroups;
    int duplicatesRemoved;
    decimal deduplicationRate;
|};

// Calculate deduplication statistics
public function calculateDedupeStats(SourceEvent[] originalEvents, SourceEvent[] deduplicatedEvents) returns DedupeStats {
    int totalEvents = originalEvents.length();
    int uniqueEvents = deduplicatedEvents.length();
    int duplicatesRemoved = totalEvents - uniqueEvents;
    decimal deduplicationRate = totalEvents > 0 ? <decimal>duplicatesRemoved / <decimal>totalEvents : 0.0d;
    
    return {
        totalEvents: totalEvents,
        uniqueEvents: uniqueEvents,
        duplicateGroups: duplicatesRemoved, // Approximation
        duplicatesRemoved: duplicatesRemoved,
        deduplicationRate: deduplicationRate
    };
}
