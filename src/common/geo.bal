// Geographic utilities - geohashing, area lookup, distance calculations
import ballerina/lang.array;
import ballerina/lang.'string;
import ballerina/math;

// Geohash precision mapping
const GEOHASH_PRECISION = 6;
const BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz";

// Calculate geohash for coordinates
public function calculateGeohash(decimal lat, decimal lon, int precision = GEOHASH_PRECISION) returns string {
    decimal[] latRange = [-90.0, 90.0];
    decimal[] lonRange = [-180.0, 180.0];
    
    string geohash = "";
    int bits = 0;
    int bitCount = 0;
    boolean evenBit = true;
    
    while geohash.length() < precision {
        decimal val;
        decimal[] range;
        
        if evenBit {
            val = lon;
            range = lonRange;
        } else {
            val = lat;
            range = latRange;
        }
        
        decimal mid = (range[0] + range[1]) / 2.0d;
        
        if val >= mid {
            bits = (bits << 1) | 1;
            range[0] = mid;
        } else {
            bits = bits << 1;
            range[1] = mid;
        }
        
        if evenBit {
            lonRange = range;
        } else {
            latRange = range;
        }
        
        evenBit = !evenBit;
        bitCount += 1;
        
        if bitCount == 5 {
            geohash += BASE32.substring(bits, bits + 1);
            bits = 0;
            bitCount = 0;
        }
    }
    
    return geohash;
}

// Calculate distance between two coordinates using Haversine formula
public function calculateDistance(decimal lat1, decimal lon1, decimal lat2, decimal lon2) returns decimal {
    const decimal EARTH_RADIUS_KM = 6371.0;
    
    decimal lat1Rad = math:toRadians(<float>lat1);
    decimal lon1Rad = math:toRadians(<float>lon1);
    decimal lat2Rad = math:toRadians(<float>lat2);
    decimal lon2Rad = math:toRadians(<float>lon2);
    
    decimal dLat = lat2Rad - lat1Rad;
    decimal dLon = lon2Rad - lon1Rad;
    
    decimal a = math:sin(<float>(dLat / 2.0d)) * math:sin(<float>(dLat / 2.0d)) +
                math:cos(<float>lat1Rad) * math:cos(<float>lat2Rad) *
                math:sin(<float>(dLon / 2.0d)) * math:sin(<float>(dLon / 2.0d));
    
    decimal c = 2.0d * math:atan2(<float>math:sqrt(<float>a), <float>math:sqrt(<float>(1.0d - a)));
    
    return <decimal>(EARTH_RADIUS_KM * <float>c);
}

// Find the closest area for given coordinates
public function findClosestArea(decimal lat, decimal lon, Area[] areas) returns Area? {
    if areas.length() == 0 {
        return ();
    }
    
    Area? closestArea = ();
    decimal minDistance = 999999.0d;
    
    foreach Area area in areas {
        decimal distance = calculateDistance(lat, lon, area.centerLat, area.centerLon);
        if distance < minDistance {
            minDistance = distance;
            closestArea = area;
        }
    }
    
    return closestArea;
}

// Simple point-in-polygon check (basic implementation)
// Real implementation should use more sophisticated algorithms
public function isPointInPolygon(decimal lat, decimal lon, decimal[][] polygon) returns boolean {
    int intersections = 0;
    int n = polygon.length();
    
    int i = 0;
    while i < n {
        decimal[] vertex1 = polygon[i];
        decimal[] vertex2 = polygon[(i + 1) % n];
        
        if ((vertex1[1] > lat) != (vertex2[1] > lat)) {
            decimal intersectX = (vertex2[0] - vertex1[0]) * (lat - vertex1[1]) / (vertex2[1] - vertex1[1]) + vertex1[0];
            if lon < intersectX {
                intersections += 1;
            }
        }
        i += 1;
    }
    
    return intersections % 2 == 1;
}

// Generate bounding box around coordinates
public function generateBoundingBox(decimal lat, decimal lon, decimal radiusKm) returns BoundingBox {
    // Rough conversion: 1 degree ≈ 111 km
    decimal latDelta = radiusKm / 111.0d;
    decimal lonDelta = radiusKm / (111.0d * math:cos(<float>math:toRadians(<float>lat)));
    
    return {
        minLat: lat - latDelta,
        minLon: lon - lonDelta,
        maxLat: lat + latDelta,
        maxLon: lon + lonDelta
    };
}

// Validate coordinate ranges
public function isValidCoordinate(decimal lat, decimal lon) returns boolean {
    return lat >= -90.0d && lat <= 90.0d && lon >= -180.0d && lon <= 180.0d;
}

// Calculate area center from polygon coordinates
public function calculatePolygonCenter(decimal[][] coordinates) returns Coordinates {
    decimal totalLat = 0.0d;
    decimal totalLon = 0.0d;
    int count = coordinates.length();
    
    foreach decimal[] coord in coordinates {
        totalLat += coord[1]; // lat
        totalLon += coord[0]; // lon
    }
    
    return {
        lat: totalLat / <decimal>count,
        lon: totalLon / <decimal>count
    };
}

// Normalize longitude to [-180, 180] range
public function normalizeLongitude(decimal lon) returns decimal {
    while lon > 180.0d {
        lon -= 360.0d;
    }
    while lon < -180.0d {
        lon += 360.0d;
    }
    return lon;
}

// Normalize latitude to [-90, 90] range
public function normalizeLatitude(decimal lat) returns decimal {
    if lat > 90.0d {
        return 90.0d;
    }
    if lat < -90.0d {
        return -90.0d;
    }
    return lat;
}

// Generate time-bucketed signature for deduplication
public function generateSignature(AlertType alertType, decimal lat, decimal lon, int timeBucketMinutes) returns string {
    string geohash = calculateGeohash(lat, lon, GEOHASH_PRECISION);
    
    // Create time bucket (round down to nearest bucket)
    int currentMinutes = <int>(time:utcNow()[0] / 60); // Unix timestamp in minutes
    int bucket = (currentMinutes / timeBucketMinutes) * timeBucketMinutes;
    
    return string `${alertType}:${geohash}:${bucket}`;
}

// Check if coordinates are within area bounds (simplified)
public function isWithinAreaBounds(decimal lat, decimal lon, Area area, decimal toleranceKm = 10.0d) returns boolean {
    decimal distance = calculateDistance(lat, lon, area.centerLat, area.centerLon);
    return distance <= toleranceKm;
}

// Geospatial clustering for similar events
public type GeospatialCluster record {|
    Coordinates center;
    decimal radiusKm;
    SourceEvent[] events;
|};

// Simple clustering algorithm based on distance
public function clusterEventsByLocation(SourceEvent[] events, decimal maxDistanceKm = 2.0d) returns GeospatialCluster[] {
    GeospatialCluster[] clusters = [];
    boolean[] processed = array:create(events.length(), false);
    
    int i = 0;
    foreach SourceEvent event in events {
        if processed[i] || event.lat is () || event.lon is () {
            i += 1;
            continue;
        }
        
        SourceEvent[] clusterEvents = [event];
        processed[i] = true;
        
        decimal lat = <decimal>event.lat;
        decimal lon = <decimal>event.lon;
        
        // Find nearby events
        int j = i + 1;
        foreach SourceEvent otherEvent in events[i+1...] {
            if processed[j] || otherEvent.lat is () || otherEvent.lon is () {
                j += 1;
                continue;
            }
            
            decimal distance = calculateDistance(lat, lon, <decimal>otherEvent.lat, <decimal>otherEvent.lon);
            if distance <= maxDistanceKm {
                clusterEvents.push(otherEvent);
                processed[j] = true;
            }
            j += 1;
        }
        
        // Calculate cluster center
        decimal totalLat = 0.0d;
        decimal totalLon = 0.0d;
        foreach SourceEvent clusterEvent in clusterEvents {
            totalLat += <decimal>clusterEvent.lat;
            totalLon += <decimal>clusterEvent.lon;
        }
        
        Coordinates center = {
            lat: totalLat / <decimal>clusterEvents.length(),
            lon: totalLon / <decimal>clusterEvents.length()
        };
        
        clusters.push({
            center: center,
            radiusKm: maxDistanceKm,
            events: clusterEvents
        });
        
        i += 1;
    }
    
    return clusters;
}
