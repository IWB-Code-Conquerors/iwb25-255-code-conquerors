// Integration tests for ClimateDesk API
import ballerina/test;
import ballerina/http;
import ballerina/time;

// Test configuration
final string BASE_URL = "http://localhost:8080";
final string WS_URL = "ws://localhost:8081";

// HTTP client for API testing
http:Client apiClient = check new(BASE_URL);

// Test health endpoint
@test:Config {}
function testHealthEndpoint() returns error? {
    http:Response response = check apiClient->get("/v1/health");
    test:assertEquals(response.statusCode, 200, "Health endpoint should return 200");
}

// Test areas endpoint
@test:Config {}
function testGetAreas() returns error? {
    http:Response response = check apiClient->get("/v1/areas");
    test:assertEquals(response.statusCode, 200, "Areas endpoint should return 200");
    
    json payload = check response.getJsonPayload();
    test:assertTrue(payload.hasKey("areas"), "Response should contain areas array");
    test:assertTrue(payload.hasKey("pagination"), "Response should contain pagination info");
}

@test:Config {}
function testGetAreasWithPagination() returns error? {
    http:Response response = check apiClient->get("/v1/areas?limit=5&offset=0");
    test:assertEquals(response.statusCode, 200, "Areas with pagination should return 200");
    
    json payload = check response.getJsonPayload();
    json areas = <json>payload.areas;
    
    if areas is json[] {
        test:assertTrue(areas.length() <= 5, "Should return at most 5 areas");
    }
}

@test:Config {}
function testGetAreasInvalidLimit() returns error? {
    http:Response response = check apiClient->get("/v1/areas?limit=200");
    test:assertEquals(response.statusCode, 400, "Invalid limit should return 400");
}

// Test specific area endpoint
@test:Config {}
function testGetSpecificArea() returns error? {
    // First get list of areas to get a valid ID
    http:Response areasResponse = check apiClient->get("/v1/areas?limit=1");
    json areasPayload = check areasResponse.getJsonPayload();
    json areas = <json>areasPayload.areas;
    
    if areas is json[] && areas.length() > 0 {
        json area = areas[0];
        string areaId = <string>area.id;
        
        http:Response response = check apiClient->get(string `/v1/areas/${areaId}`);
        test:assertEquals(response.statusCode, 200, "Specific area should return 200");
        
        json payload = check response.getJsonPayload();
        test:assertEquals(<string>payload.id, areaId, "Returned area should have correct ID");
    }
}

@test:Config {}
function testGetNonexistentArea() returns error? {
    http:Response response = check apiClient->get("/v1/areas/nonexistent_area");
    test:assertEquals(response.statusCode, 404, "Nonexistent area should return 404");
}

// Test alerts endpoint
@test:Config {}
function testGetAlerts() returns error? {
    http:Response response = check apiClient->get("/v1/alerts");
    test:assertEquals(response.statusCode, 200, "Alerts endpoint should return 200");
    
    json payload = check response.getJsonPayload();
    test:assertTrue(payload.hasKey("alerts"), "Response should contain alerts array");
    test:assertTrue(payload.hasKey("pagination"), "Response should contain pagination info");
}

@test:Config {}
function testGetAlertsWithFilters() returns error? {
    // Test with area filter
    http:Response response1 = check apiClient->get("/v1/alerts?area_id=colombo_1");
    test:assertEquals(response1.statusCode, 200, "Alerts with area filter should return 200");
    
    // Test with level filter
    http:Response response2 = check apiClient->get("/v1/alerts?level=WARNING");
    test:assertEquals(response2.statusCode, 200, "Alerts with level filter should return 200");
    
    // Test with type filter
    http:Response response3 = check apiClient->get("/v1/alerts?type=RAIN");
    test:assertEquals(response3.statusCode, 200, "Alerts with type filter should return 200");
    
    // Test with since filter (ISO timestamp)
    string since = time:utcNow().toString();
    http:Response response4 = check apiClient->get(string `/v1/alerts?since=${since}`);
    test:assertEquals(response4.statusCode, 200, "Alerts with since filter should return 200");
}

@test:Config {}
function testGetAlertsInvalidFilters() returns error? {
    // Invalid level
    http:Response response1 = check apiClient->get("/v1/alerts?level=INVALID");
    test:assertEquals(response1.statusCode, 400, "Invalid level should return 400");
    
    // Invalid type
    http:Response response2 = check apiClient->get("/v1/alerts?type=INVALID");
    test:assertEquals(response2.statusCode, 400, "Invalid type should return 400");
    
    // Invalid date format
    http:Response response3 = check apiClient->get("/v1/alerts?since=invalid_date");
    test:assertEquals(response3.statusCode, 400, "Invalid date should return 400");
}

// Test proximity endpoints
@test:Config {}
function testGetAreasNear() returns error? {
    // Test with Colombo coordinates
    http:Response response = check apiClient->get("/v1/areas/near?lat=6.9271&lon=79.8612&radius_km=10");
    test:assertEquals(response.statusCode, 200, "Areas near endpoint should return 200");
    
    json payload = check response.getJsonPayload();
    test:assertTrue(payload is json[], "Response should be an array of areas");
}

@test:Config {}
function testGetAreasNearInvalidCoordinates() returns error? {
    // Invalid latitude
    http:Response response1 = check apiClient->get("/v1/areas/near?lat=91&lon=0&radius_km=10");
    test:assertEquals(response1.statusCode, 400, "Invalid latitude should return 400");
    
    // Invalid longitude
    http:Response response2 = check apiClient->get("/v1/areas/near?lat=0&lon=181&radius_km=10");
    test:assertEquals(response2.statusCode, 400, "Invalid longitude should return 400");
    
    // Invalid radius
    http:Response response3 = check apiClient->get("/v1/areas/near?lat=0&lon=0&radius_km=200");
    test:assertEquals(response3.statusCode, 400, "Invalid radius should return 400");
}

@test:Config {}
function testGetAlertsNear() returns error? {
    http:Response response = check apiClient->get("/v1/alerts/near?lat=6.9271&lon=79.8612&radius_km=10");
    test:assertEquals(response.statusCode, 200, "Alerts near endpoint should return 200");
    
    json payload = check response.getJsonPayload();
    test:assertTrue(payload is json[], "Response should be an array of alerts");
}

// Test area lookup
@test:Config {}
function testAreasLookup() returns error? {
    http:Response response = check apiClient->get("/v1/areas/lookup?lat=6.9271&lon=79.8612");
    
    // Could return 200 (area found) or 404 (no area at coordinates)
    test:assertTrue(response.statusCode == 200 || response.statusCode == 404, 
                   "Areas lookup should return 200 or 404");
    
    if response.statusCode == 200 {
        json payload = check response.getJsonPayload();
        test:assertTrue(payload.hasKey("id"), "Found area should have ID");
        test:assertTrue(payload.hasKey("name"), "Found area should have name");
    }
}

// Test stats endpoint (if public stats enabled)
@test:Config {}
function testGetStats() returns error? {
    http:Response response = check apiClient->get("/v1/stats");
    
    // Could return 200 (enabled) or 403 (disabled)
    test:assertTrue(response.statusCode == 200 || response.statusCode == 403,
                   "Stats endpoint should return 200 or 403");
    
    if response.statusCode == 200 {
        json payload = check response.getJsonPayload();
        test:assertTrue(payload.hasKey("totalAlerts"), "Stats should contain totalAlerts");
        test:assertTrue(payload.hasKey("activeAlerts"), "Stats should contain activeAlerts");
    }
}

// Test public alert report endpoint (if enabled)
@test:Config {}
function testSubmitPublicReport() returns error? {
    json reportPayload = {
        "lat": 6.9271,
        "lon": 79.8612,
        "eventType": "RAIN",
        "severity": 2,
        "description": "Heavy rainfall observed in the area with flooding on main roads"
    };
    
    http:Response response = check apiClient->post("/v1/alerts/report", reportPayload);
    
    // Could return 201 (created), 403 (disabled), or 400 (validation error)
    test:assertTrue(response.statusCode == 201 || response.statusCode == 403 || response.statusCode == 400,
                   "Public report should return 201, 403, or 400");
}

@test:Config {}
function testSubmitInvalidPublicReport() returns error? {
    json invalidPayload = {
        "lat": 91, // Invalid latitude
        "lon": 79.8612,
        "eventType": "RAIN",
        "severity": 2,
        "description": "Test"
    };
    
    http:Response response = check apiClient->post("/v1/alerts/report", invalidPayload);
    
    // Should return 400 (bad request) or 403 (disabled)
    test:assertTrue(response.statusCode == 400 || response.statusCode == 403,
                   "Invalid report should return 400 or 403");
}

// Test notification test endpoints (if enabled)
@test:Config {}
function testNotificationEndpoints() returns error? {
    // Test SMS notification
    json smsPayload = {
        "channel": "SMS",
        "message": "Test message",
        "phoneNumber": "+94712345678"
    };
    
    http:Response smsResponse = check apiClient->post("/v1/test/notify", smsPayload);
    test:assertTrue(smsResponse.statusCode == 200 || smsResponse.statusCode == 403,
                   "SMS test should return 200 or 403");
    
    // Test Telegram notification
    json telegramPayload = {
        "channel": "TELEGRAM",
        "message": "Test message",
        "chatId": "123456789"
    };
    
    http:Response telegramResponse = check apiClient->post("/v1/test/notify", telegramPayload);
    test:assertTrue(telegramResponse.statusCode == 200 || telegramResponse.statusCode == 403,
                   "Telegram test should return 200 or 403");
}

// Test CORS headers
@test:Config {}
function testCorsHeaders() returns error? {
    http:Response response = check apiClient->options("/v1/health");
    
    // Check CORS headers are present
    string? accessControlAllowOrigin = response.getHeader("Access-Control-Allow-Origin");
    test:assertTrue(accessControlAllowOrigin is string, "CORS Allow-Origin header should be present");
    
    string? accessControlAllowMethods = response.getHeader("Access-Control-Allow-Methods");
    test:assertTrue(accessControlAllowMethods is string, "CORS Allow-Methods header should be present");
}

// Test rate limiting and error handling
@test:Config {}
function testErrorHandling() returns error? {
    // Test with malformed JSON
    http:Response response1 = check apiClient->post("/v1/alerts/report", "invalid json");
    test:assertEquals(response1.statusCode, 400, "Malformed JSON should return 400");
    
    // Test with unsupported method
    http:Response response2 = check apiClient->patch("/v1/health", ());
    test:assertEquals(response2.statusCode, 405, "Unsupported method should return 405");
}

// Performance test - basic load testing
@test:Config {}
function testBasicLoad() returns error? {
    int requestCount = 10;
    int successCount = 0;
    
    foreach int i in 0 ..< requestCount {
        http:Response|error response = apiClient->get("/v1/health");
        if response is http:Response && response.statusCode == 200 {
            successCount += 1;
        }
    }
    
    decimal successRate = <decimal>successCount / <decimal>requestCount;
    test:assertTrue(successRate >= 0.9, "Success rate should be at least 90%");
}
