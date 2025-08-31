// Data normalization utilities - units, timezones, type mapping
import ballerina/time;
import ballerina/lang.'string;
import ballerina/lang.regexp;

// Unit conversion utilities
public function normalizeRainfallToMmPerHour(decimal value, string unit) returns decimal|error {
    match unit.toLowerAscii() {
        "mm/hr"|"mm/h"|"mmh" => {
            return value;
        }
        "mm/min"|"mm/m" => {
            return value * 60.0d;
        }
        "mm/day"|"mm/d" => {
            return value / 24.0d;
        }
        "in/hr"|"in/h"|"inch/hr" => {
            return value * 25.4d; // inches to mm
        }
        "in/day"|"in/d"|"inch/day" => {
            return value * 25.4d / 24.0d;
        }
        _ => {
            return error(string `Unsupported rainfall unit: ${unit}`);
        }
    }
}

// Temperature normalization to Celsius
public function normalizeTemperatureToCelsius(decimal value, string unit) returns decimal|error {
    match unit.toLowerAscii() {
        "c"|"celsius"|"°c" => {
            return value;
        }
        "f"|"fahrenheit"|"°f" => {
            return (value - 32.0d) * 5.0d / 9.0d;
        }
        "k"|"kelvin" => {
            return value - 273.15d;
        }
        _ => {
            return error(string `Unsupported temperature unit: ${unit}`);
        }
    }
}

// Wind speed normalization to km/h
public function normalizeWindSpeedToKmh(decimal value, string unit) returns decimal|error {
    match unit.toLowerAscii() {
        "kmh"|"km/h"|"kph" => {
            return value;
        }
        "ms"|"m/s"|"mps" => {
            return value * 3.6d;
        }
        "mph"|"mi/h" => {
            return value * 1.60934d;
        }
        "knots"|"kt"|"kn" => {
            return value * 1.852d;
        }
        _ => {
            return error(string `Unsupported wind speed unit: ${unit}`);
        }
    }
}

// Water level normalization to meters
public function normalizeWaterLevelToMeters(decimal value, string unit) returns decimal|error {
    match unit.toLowerAscii() {
        "m"|"meters"|"metre" => {
            return value;
        }
        "cm"|"centimeters"|"centimetre" => {
            return value / 100.0d;
        }
        "mm"|"millimeters"|"millimetre" => {
            return value / 1000.0d;
        }
        "ft"|"feet"|"foot" => {
            return value * 0.3048d;
        }
        "in"|"inches"|"inch" => {
            return value * 0.0254d;
        }
        _ => {
            return error(string `Unsupported water level unit: ${unit}`);
        }
    }
}

// AQI normalization to standard US AQI scale (0-500)
public function normalizeAqiToUsScale(decimal value, string standard) returns decimal|error {
    match standard.toLowerAscii() {
        "us"|"us_aqi"|"aqi" => {
            return value;
        }
        "eu"|"eu_aqi"|"caqi" => {
            // Rough conversion from EU CAQI to US AQI
            if value <= 25.0d {
                return value * 2.0d; // Good
            } else if value <= 50.0d {
                return 50.0d + (value - 25.0d) * 2.0d; // Moderate
            } else if value <= 75.0d {
                return 100.0d + (value - 50.0d) * 2.0d; // Unhealthy for sensitive
            } else if value <= 100.0d {
                return 150.0d + (value - 75.0d) * 2.0d; // Unhealthy
            } else {
                return 200.0d + (value - 100.0d) * 3.0d; // Very unhealthy+
            }
        }
        "raw_pm25" => {
            // Convert PM2.5 µg/m³ to US AQI
            return pm25ToUsAqi(value);
        }
        "raw_pm10" => {
            // Convert PM10 µg/m³ to US AQI
            return pm10ToUsAqi(value);
        }
        _ => {
            return error(string `Unsupported AQI standard: ${standard}`);
        }
    }
}

// PM2.5 to US AQI conversion
function pm25ToUsAqi(decimal pm25) returns decimal {
    // US EPA PM2.5 AQI breakpoints
    if pm25 <= 12.0d {
        return linearInterpolate(pm25, 0.0d, 12.0d, 0.0d, 50.0d);
    } else if pm25 <= 35.4d {
        return linearInterpolate(pm25, 12.1d, 35.4d, 51.0d, 100.0d);
    } else if pm25 <= 55.4d {
        return linearInterpolate(pm25, 35.5d, 55.4d, 101.0d, 150.0d);
    } else if pm25 <= 150.4d {
        return linearInterpolate(pm25, 55.5d, 150.4d, 151.0d, 200.0d);
    } else if pm25 <= 250.4d {
        return linearInterpolate(pm25, 150.5d, 250.4d, 201.0d, 300.0d);
    } else {
        return linearInterpolate(pm25, 250.5d, 500.4d, 301.0d, 500.0d);
    }
}

// PM10 to US AQI conversion
function pm10ToUsAqi(decimal pm10) returns decimal {
    // US EPA PM10 AQI breakpoints
    if pm10 <= 54.0d {
        return linearInterpolate(pm10, 0.0d, 54.0d, 0.0d, 50.0d);
    } else if pm10 <= 154.0d {
        return linearInterpolate(pm10, 55.0d, 154.0d, 51.0d, 100.0d);
    } else if pm10 <= 254.0d {
        return linearInterpolate(pm10, 155.0d, 254.0d, 101.0d, 150.0d);
    } else if pm10 <= 354.0d {
        return linearInterpolate(pm10, 255.0d, 354.0d, 151.0d, 200.0d);
    } else if pm10 <= 424.0d {
        return linearInterpolate(pm10, 355.0d, 424.0d, 201.0d, 300.0d);
    } else {
        return linearInterpolate(pm10, 425.0d, 604.0d, 301.0d, 500.0d);
    }
}

// Linear interpolation helper
function linearInterpolate(decimal x, decimal x1, decimal x2, decimal y1, decimal y2) returns decimal {
    return y1 + (x - x1) * (y2 - y1) / (x2 - x1);
}

// Time zone normalization
public function normalizeToUtc(string timestamp, string? timezone = ()) returns time:Utc|error {
    // Parse timestamp - supports multiple formats
    string[] formats = [
        "yyyy-MM-dd'T'HH:mm:ss'Z'",
        "yyyy-MM-dd'T'HH:mm:ssXXX",
        "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy/MM/dd HH:mm:ss",
        "dd/MM/yyyy HH:mm:ss"
    ];
    
    time:Utc|error parsedTime = error("Unable to parse timestamp");
    
    foreach string format in formats {
        time:Utc|error result = time:utcFromString(timestamp, format);
        if result is time:Utc {
            parsedTime = result;
            break;
        }
    }
    
    if parsedTime is error {
        return parsedTime;
    }
    
    // If timezone is provided and it's not UTC, apply offset
    if timezone is string && timezone != "UTC" && timezone != "Z" {
        // Simple timezone handling - in production, use proper timezone library
        match timezone {
            "Asia/Colombo"|"+05:30" => {
                return time:utcAddSeconds(parsedTime, -19800); // -5.5 hours
            }
            "Asia/Karachi"|"+05:00" => {
                return time:utcAddSeconds(parsedTime, -18000); // -5 hours
            }
            "Asia/Dhaka"|"+06:00" => {
                return time:utcAddSeconds(parsedTime, -21600); // -6 hours
            }
            _ => {
                // Default to parsed time if timezone not recognized
                return parsedTime;
            }
        }
    }
    
    return parsedTime;
}

// Alert type mapping from raw source types
public function mapToAlertType(string rawType) returns AlertType|error {
    string normalizedType = rawType.toLowerAscii().trim();
    
    // Rain/precipitation mapping
    if regexp:isMatch(re `(rain|precipitation|precip|downpour|shower|storm|cloudburst)`, normalizedType) {
        return RAIN;
    }
    
    // Flood mapping
    if regexp:isMatch(re `(flood|flooding|inundation|overflow|waterlog|submerg)`, normalizedType) {
        return FLOOD;
    }
    
    // Heat mapping
    if regexp:isMatch(re `(heat|hot|temperature|thermal|scorching)`, normalizedType) {
        return HEAT;
    }
    
    // Air quality mapping
    if regexp:isMatch(re `(air|aqi|pm2\.5|pm10|pollution|smog|haze|quality)`, normalizedType) {
        return AQI;
    }
    
    return error(string `Unable to map type '${rawType}' to AlertType`);
}

// Severity hint normalization (0.0-1.0)
public function normalizeSeverityHint(decimal|string value, string? context = ()) returns decimal {
    decimal normalizedValue;
    
    if value is decimal {
        normalizedValue = value;
    } else {
        // Try to parse string as decimal
        decimal|error parsed = decimal:fromString(value);
        if parsed is error {
            // Try to extract numerical value from text
            string numericPart = regexp:replace(value, re `[^\d.]`, "");
            decimal|error extracted = decimal:fromString(numericPart);
            normalizedValue = extracted is decimal ? extracted : 0.5d;
        } else {
            normalizedValue = parsed;
        }
    }
    
    // Normalize based on context or value range
    if context is string {
        match context.toLowerAscii() {
            "percentage" => {
                return normalizedValue / 100.0d;
            }
            "scale_10" => {
                return normalizedValue / 10.0d;
            }
            "scale_100" => {
                return normalizedValue / 100.0d;
            }
        }
    }
    
    // Auto-detect scale and normalize
    if normalizedValue > 1.0d {
        if normalizedValue <= 10.0d {
            return normalizedValue / 10.0d;
        } else if normalizedValue <= 100.0d {
            return normalizedValue / 100.0d;
        } else {
            return 1.0d; // Cap at maximum
        }
    }
    
    // Already in 0.0-1.0 range
    return normalizedValue > 1.0d ? 1.0d : (normalizedValue < 0.0d ? 0.0d : normalizedValue);
}

// Normalize probability/confidence values
public function normalizeProbability(decimal|string value) returns decimal {
    return normalizeSeverityHint(value, "percentage");
}

// Clean and normalize text content
public function normalizeTextContent(string? text) returns string {
    if text is () {
        return "";
    }
    
    // Remove extra whitespace and normalize
    string cleaned = regexp:replaceAll(text, re `\s+`, " ").trim();
    
    // Remove common HTML entities
    cleaned = 'string:replace(cleaned, "&amp;", "&");
    cleaned = 'string:replace(cleaned, "&lt;", "<");
    cleaned = 'string:replace(cleaned, "&gt;", ">");
    cleaned = 'string:replace(cleaned, "&quot;", "\"");
    cleaned = 'string:replace(cleaned, "&#39;", "'");
    
    return cleaned;
}

// Extract numerical intensity from text
public function extractIntensityFromText(string text) returns decimal? {
    // Look for patterns like "85.5mm/hr", "Category 4", "Level 3", etc.
    string[] patterns = [
        "([0-9]+\\.?[0-9]*)(\\s*mm/h)",
        "([0-9]+\\.?[0-9]*)(\\s*km/h)",
        "([0-9]+\\.?[0-9]*)(\\s*m/s)",
        "level\\s+([0-9]+)",
        "category\\s+([0-9]+)",
        "([0-9]+\\.?[0-9]*)(\\s*aqi)"
    ];
    
    foreach string pattern in patterns {
        regexp:Groups? matches = regexp:search(text.toLowerAscii(), re `${pattern}`);
        if matches is regexp:Groups {
            string? numStr = matches.groups[0];
            if numStr is string {
                decimal|error num = decimal:fromString(numStr);
                if num is decimal {
                    return num;
                }
            }
        }
    }
    
    return ();
}

// Standard data validation
public function validateNormalizedData(SourceEvent event) returns string[] {
    string[] errors = [];
    
    // Validate coordinates
    if event.lat is decimal && event.lon is decimal {
        if !isValidCoordinate(event.lat, event.lon) {
            errors.push("Invalid coordinates");
        }
    }
    
    // Validate time
    if event.startedAt[0] > time:utcNow()[0] + 86400 { // More than 1 day in future
        errors.push("Start time too far in future");
    }
    
    // Validate severity hint
    if event.severityHint is decimal {
        if event.severityHint < 0.0d || event.severityHint > 1.0d {
            errors.push("Severity hint must be between 0.0 and 1.0");
        }
    }
    
    // Validate probability
    if event.probability is decimal {
        if event.probability < 0.0d || event.probability > 1.0d {
            errors.push("Probability must be between 0.0 and 1.0");
        }
    }
    
    return errors;
}
