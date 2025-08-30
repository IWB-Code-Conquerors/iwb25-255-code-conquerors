// Unit tests for core utility functions
import ballerina/test;
import ballerina/time;

// Test geospatial utilities
@test:Config {}
function testCalculateDistance() {
    // Test distance calculation between Colombo and Kandy
    decimal colomboLat = 6.9271;
    decimal colomboLon = 79.8612;
    decimal kandyLat = 7.2906;
    decimal kandyLon = 80.6337;
    
    decimal distance = calculateDistance(colomboLat, colomboLon, kandyLat, kandyLon);
    
    // Distance should be approximately 116 km
    test:assertTrue(distance > 110.0 && distance < 120.0, "Distance between Colombo and Kandy should be around 116km");
}

@test:Config {}
function testGeohash() {
    decimal lat = 6.9271;
    decimal lon = 79.8612;
    
    string hash = geohash(lat, lon, 8);
    
    test:assertTrue(hash.length() == 8, "Geohash should have requested precision");
    test:assertTrue(hash.matches("^[0-9a-z]+$"), "Geohash should contain only lowercase alphanumeric characters");
}

@test:Config {}
function testValidateCoordinates() {
    // Valid coordinates
    test:assertTrue(validateCoordinates(6.9271, 79.8612), "Valid Colombo coordinates should pass");
    test:assertTrue(validateCoordinates(-90.0, -180.0), "Valid extreme coordinates should pass");
    test:assertTrue(validateCoordinates(90.0, 180.0), "Valid extreme coordinates should pass");
    
    // Invalid coordinates
    test:assertFalse(validateCoordinates(91.0, 0.0), "Latitude > 90 should fail");
    test:assertFalse(validateCoordinates(-91.0, 0.0), "Latitude < -90 should fail");
    test:assertFalse(validateCoordinates(0.0, 181.0), "Longitude > 180 should fail");
    test:assertFalse(validateCoordinates(0.0, -181.0), "Longitude < -180 should fail");
}

// Test data normalization
@test:Config {}
function testNormalizeTemperature() {
    // Test Celsius to Celsius (no conversion)
    decimal tempC = normalizeTemperature(25.0, "celsius");
    test:assertEquals(tempC, 25.0, "Celsius to Celsius should not change");
    
    // Test Fahrenheit to Celsius
    decimal tempF = normalizeTemperature(77.0, "fahrenheit");
    test:assertTrue(tempF > 24.9 && tempF < 25.1, "77°F should be approximately 25°C");
    
    // Test Kelvin to Celsius
    decimal tempK = normalizeTemperature(298.15, "kelvin");
    test:assertTrue(tempK > 24.9 && tempK < 25.1, "298.15K should be approximately 25°C");
}

@test:Config {}
function testNormalizeRainfall() {
    // Test mm to mm (no conversion)
    decimal rainMm = normalizeRainfall(50.0, "mm");
    test:assertEquals(rainMm, 50.0, "mm to mm should not change");
    
    // Test inches to mm
    decimal rainIn = normalizeRainfall(1.0, "inches");
    test:assertTrue(rainIn > 25.3 && rainIn < 25.5, "1 inch should be approximately 25.4mm");
}

@test:Config {}
function testMapAlertType() {
    test:assertEquals(mapAlertType("precipitation"), RAIN, "precipitation should map to RAIN");
    test:assertEquals(mapAlertType("rainfall"), RAIN, "rainfall should map to RAIN");
    test:assertEquals(mapAlertType("flooding"), FLOOD, "flooding should map to FLOOD");
    test:assertEquals(mapAlertType("temperature"), HEAT, "temperature should map to HEAT");
    test:assertEquals(mapAlertType("air quality"), AQI, "air quality should map to AQI");
    test:assertEquals(mapAlertType("unknown"), RAIN, "unknown should default to RAIN");
}

// Test deduplication
@test:Config {}
function testGenerateSignature() {
    NormalizedEvent event1 = {
        id: "test1",
        source: "test_source",
        eventType: RAIN,
        areaId: "area1",
        lat: 6.9271,
        lon: 79.8612,
        startedAt: time:utcNow(),
        endsAt: (),
        normalizedData: {"rainfall_mm": 50.0},
        metadata: {},
        processedAt: time:utcNow()
    };
    
    string signature1 = generateSignature(event1);
    test:assertTrue(signature1.length() > 0, "Signature should not be empty");
    
    // Same event should generate same signature
    string signature2 = generateSignature(event1);
    test:assertEquals(signature1, signature2, "Same event should generate same signature");
}

@test:Config {}
function testCalculateTextSimilarity() {
    // Identical text
    decimal similarity1 = calculateTextSimilarity("hello world", "hello world");
    test:assertEquals(similarity1, 1.0, "Identical text should have similarity 1.0");
    
    // Completely different text
    decimal similarity2 = calculateTextSimilarity("hello", "goodbye");
    test:assertTrue(similarity2 < 0.5, "Different text should have low similarity");
    
    // Similar text
    decimal similarity3 = calculateTextSimilarity("heavy rain", "heavy rainfall");
    test:assertTrue(similarity3 > 0.5, "Similar text should have moderate similarity");
}

// Test severity scoring
@test:Config {}
function testCalculateBaseSeverity() {
    NormalizedEvent rainEvent = {
        id: "test_rain",
        source: "test",
        eventType: RAIN,
        areaId: "area1",
        lat: 6.9271,
        lon: 79.8612,
        startedAt: time:utcNow(),
        endsAt: (),
        normalizedData: {"rainfall_mm": 75.0}, // Heavy rain
        metadata: {},
        processedAt: time:utcNow()
    };
    
    int severity = calculateBaseSeverity(rainEvent);
    test:assertTrue(severity > 50, "Heavy rain should have high base severity");
    
    NormalizedEvent lightRainEvent = {
        id: "test_light_rain",
        source: "test",
        eventType: RAIN,
        areaId: "area1",
        lat: 6.9271,
        lon: 79.8612,
        startedAt: time:utcNow(),
        endsAt: (),
        normalizedData: {"rainfall_mm": 5.0}, // Light rain
        metadata: {},
        processedAt: time:utcNow()
    };
    
    int lightSeverity = calculateBaseSeverity(lightRainEvent);
    test:assertTrue(lightSeverity < 30, "Light rain should have low base severity");
}

// Test message templating
@test:Config {}
function testGenerateHeadlines() {
    NormalizedEvent event = {
        id: "test_event",
        source: "test",
        eventType: RAIN,
        areaId: "colombo_1",
        lat: 6.9271,
        lon: 79.8612,
        startedAt: time:utcNow(),
        endsAt: (),
        normalizedData: {"rainfall_mm": 50.0},
        metadata: {},
        processedAt: time:utcNow()
    };
    
    MultiLanguageText headlines = generateHeadlines(event, WARNING);
    
    test:assertTrue(headlines.en.length() > 0, "English headline should not be empty");
    test:assertTrue(headlines.en.includes("Rain"), "Headline should mention rain");
    test:assertTrue(headlines.en.includes("Warning"), "Headline should mention warning level");
}

@test:Config {}
function testGenerateAdvice() {
    NormalizedEvent event = {
        id: "test_event",
        source: "test",
        eventType: FLOOD,
        areaId: "colombo_1",
        lat: 6.9271,
        lon: 79.8612,
        startedAt: time:utcNow(),
        endsAt: (),
        normalizedData: {"water_level_m": 2.0},
        metadata: {},
        processedAt: time:utcNow()
    };
    
    MultiLanguageText advice = generateAdvice(event, WATCH);
    
    test:assertTrue(advice.en.length() > 0, "English advice should not be empty");
    test:assertTrue(advice.en.includes("flood") || advice.en.includes("water"), "Advice should mention flooding");
}

// Test configuration
@test:Config {}
function testGetConfig() {
    Config config = getConfig();
    
    test:assertTrue(config.server.port > 0, "Server port should be positive");
    test:assertTrue(config.websocket.port > 0, "WebSocket port should be positive");
    test:assertTrue(config.database.host.length() > 0, "Database host should not be empty");
    test:assertTrue(config.database.name.length() > 0, "Database name should not be empty");
}

@test:Config {}
function testValidateConfig() {
    Config config = getConfig();
    
    error? validation = validateConfig(config);
    test:assertTrue(validation is (), "Default configuration should be valid");
}

// Test alert type and level enums
@test:Config {}
function testAlertTypeFromString() {
    AlertType|error rainType = AlertType.fromString("RAIN");
    test:assertTrue(rainType is AlertType, "RAIN string should parse correctly");
    test:assertEquals(rainType, RAIN, "Parsed type should equal RAIN enum");
    
    AlertType|error invalidType = AlertType.fromString("INVALID");
    test:assertTrue(invalidType is error, "Invalid type string should return error");
}

@test:Config {}
function testAlertLevelFromString() {
    AlertLevel|error warningLevel = AlertLevel.fromString("WARNING");
    test:assertTrue(warningLevel is AlertLevel, "WARNING string should parse correctly");
    test:assertEquals(warningLevel, WARNING, "Parsed level should equal WARNING enum");
    
    AlertLevel|error invalidLevel = AlertLevel.fromString("INVALID");
    test:assertTrue(invalidLevel is error, "Invalid level string should return error");
}
