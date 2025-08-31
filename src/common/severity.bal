// Severity scoring engine - transparent calculation with factor breakdown
import ballerina/time;
import ballerina/math;

// Default severity configuration
const SeverityWeights DEFAULT_WEIGHTS = {
    weightType: 0.30,
    weightProbability: 0.20,
    weightIntensity: 0.25,
    weightPopulation: 0.15,
    weightTrend: 0.10,
    weightDecay: 0.05
};

const AlertThresholds DEFAULT_THRESHOLDS = {
    advisoryMin: 0,
    watchMin: 40,
    warningMin: 70
};

// Calculate severity score for an alert
public function calculateSeverityScore(SourceEvent event, Area? area, SeverityWeights weights = DEFAULT_WEIGHTS) returns [int, ScoreFactors] {
    // Base score by type
    decimal baseScore = getBaseTypeScore(event.eventType);
    
    // Probability factor
    decimal probabilityScore = (event.probability ?: 0.5d) * 100.0d;
    
    // Intensity factor
    decimal intensityScore = calculateIntensityScore(event);
    
    // Population factor
    decimal populationScore = calculatePopulationScore(area);
    
    // Trend factor (future enhancement - currently using severity hint)
    decimal trendScore = calculateTrendScore(event);
    
    // Time decay factor
    decimal decayScore = calculateDecayScore(event.startedAt);
    
    // Calculate weighted total
    decimal totalScore = 
        weights.weightType * baseScore +
        weights.weightProbability * probabilityScore +
        weights.weightIntensity * intensityScore +
        weights.weightPopulation * populationScore +
        weights.weightTrend * trendScore -
        weights.weightDecay * decayScore;
    
    // Clamp to 0-100 range
    int finalScore = <int>math:max(0.0, math:min(100.0, <float>totalScore));
    
    ScoreFactors breakdown = {
        baseType: weights.weightType * baseScore,
        probability: weights.weightProbability * probabilityScore,
        intensity: weights.weightIntensity * intensityScore,
        population: weights.weightPopulation * populationScore,
        trend: weights.weightTrend * trendScore,
        decay: -weights.weightDecay * decayScore
    };
    
    return [finalScore, breakdown];
}

// Get base score by alert type
function getBaseTypeScore(string eventType) returns decimal {
    AlertType|error alertType = mapToAlertType(eventType);
    
    if alertType is error {
        return 30.0d; // Default score for unknown types
    }
    
    match alertType {
        FLOOD => {
            return 40.0d; // Floods are generally high priority
        }
        RAIN => {
            return 35.0d; // Heavy rain can cause multiple issues
        }
        HEAT => {
            return 30.0d; // Heat waves build up gradually
        }
        AQI => {
            return 25.0d; // Air quality issues are important but usually gradual
        }
    }
}

// Calculate intensity score based on measurements
function calculateIntensityScore(SourceEvent event) returns decimal {
    decimal intensityScore = 50.0d; // Default moderate intensity
    
    // Use severity hint if available
    if event.severityHint is decimal {
        intensityScore = event.severityHint * 100.0d;
    } else if event.rawText is string {
        // Try to extract intensity from text
        decimal? extractedIntensity = extractIntensityFromText(event.rawText);
        if extractedIntensity is decimal {
            intensityScore = normalizeIntensityByType(extractedIntensity, event.eventType);
        }
    }
    
    return math:max(0.0, math:min(100.0, <float>intensityScore));
}

// Normalize extracted intensity values by event type
function normalizeIntensityByType(decimal value, string eventType) returns decimal {
    AlertType|error alertType = mapToAlertType(eventType);
    
    if alertType is error {
        return 50.0d;
    }
    
    match alertType {
        RAIN => {
            // Rain intensity in mm/hr
            if value < 2.5d {
                return 10.0d; // Light rain
            } else if value < 10.0d {
                return 30.0d; // Moderate rain
            } else if value < 50.0d {
                return 60.0d; // Heavy rain
            } else {
                return 90.0d; // Very heavy rain
            }
        }
        FLOOD => {
            // Flood levels - assume in meters above normal
            if value < 0.5d {
                return 40.0d; // Minor flooding
            } else if value < 1.0d {
                return 65.0d; // Moderate flooding
            } else if value < 2.0d {
                return 85.0d; // Major flooding
            } else {
                return 95.0d; // Extreme flooding
            }
        }
        HEAT => {
            // Temperature in Celsius
            if value < 35.0d {
                return 20.0d; // Warm
            } else if value < 40.0d {
                return 50.0d; // Hot
            } else if value < 45.0d {
                return 75.0d; // Very hot
            } else {
                return 95.0d; // Extremely hot
            }
        }
        AQI => {
            // AQI values
            if value < 50.0d {
                return 10.0d; // Good
            } else if value < 100.0d {
                return 30.0d; // Moderate
            } else if value < 150.0d {
                return 55.0d; // Unhealthy for sensitive
            } else if value < 200.0d {
                return 75.0d; // Unhealthy
            } else if value < 300.0d {
                return 90.0d; // Very unhealthy
            } else {
                return 100.0d; // Hazardous
            }
        }
    }
}

// Calculate population impact score
function calculatePopulationScore(Area? area) returns decimal {
    if area is () {
        return 50.0d; // Default moderate impact if area unknown
    }
    
    int population = area.population;
    
    // Population impact scaling
    if population < 10000 {
        return 20.0d; // Low impact
    } else if population < 50000 {
        return 40.0d; // Moderate impact
    } else if population < 100000 {
        return 60.0d; // High impact
    } else if population < 500000 {
        return 80.0d; // Very high impact
    } else {
        return 100.0d; // Extreme impact
    }
}

// Calculate trend score (currently using severity hint as proxy)
function calculateTrendScore(SourceEvent event) returns decimal {
    // Future enhancement: analyze historical data for trends
    // For now, use severity hint or default
    if event.severityHint is decimal {
        return event.severityHint * 50.0d; // Scale down trend impact
    }
    
    return 25.0d; // Default neutral trend
}

// Calculate time decay score (reduces score for older events)
function calculateDecayScore(time:Utc eventTime) returns decimal {
    time:Utc now = time:utcNow();
    decimal ageHours = <decimal>(now[0] - eventTime[0]) / 3600.0d;
    
    // Events older than 6 hours start to decay significantly
    if ageHours < 1.0d {
        return 0.0d; // No decay for recent events
    } else if ageHours < 6.0d {
        return ageHours * 5.0d; // Gradual decay
    } else {
        return 30.0d + (ageHours - 6.0d) * 10.0d; // Faster decay for old events
    }
}

// Determine alert level from score
public function getAlertLevel(int score, AlertThresholds thresholds = DEFAULT_THRESHOLDS) returns AlertLevel {
    if score >= thresholds.warningMin {
        return WARNING;
    } else if score >= thresholds.watchMin {
        return WATCH;
    } else {
        return ADVISORY;
    }
}

// Calculate aggregate score for multiple events in same area
public function calculateAggregateScore(SourceEvent[] events, Area? area, SeverityWeights weights = DEFAULT_WEIGHTS) returns [int, ScoreFactors, SourceInfo[]] {
    if events.length() == 0 {
        return [0, {baseType: 0.0d, probability: 0.0d, intensity: 0.0d, population: 0.0d, trend: 0.0d, decay: 0.0d}, []];
    }
    
    if events.length() == 1 {
        [int score, ScoreFactors factors] = calculateSeverityScore(events[0], area, weights);
        SourceInfo[] sources = [{
            name: events[0].source,
            confidence: events[0].probability ?: 0.8d,
            timestamp: events[0].startedAt
        }];
        return [score, factors, sources];
    }
    
    // For multiple events, use weighted average with boosting for multiple sources
    decimal totalWeight = 0.0d;
    decimal weightedScore = 0.0d;
    ScoreFactors aggregateFactors = {baseType: 0.0d, probability: 0.0d, intensity: 0.0d, population: 0.0d, trend: 0.0d, decay: 0.0d};
    SourceInfo[] sources = [];
    
    foreach SourceEvent event in events {
        [int score, ScoreFactors factors] = calculateSeverityScore(event, area, weights);
        decimal confidence = event.probability ?: 0.8d;
        decimal eventWeight = confidence * <decimal>getSourcePriority(event.source, {});
        
        weightedScore += <decimal>score * eventWeight;
        totalWeight += eventWeight;
        
        // Aggregate factors
        aggregateFactors.baseType += factors.baseType * eventWeight;
        aggregateFactors.probability += factors.probability * eventWeight;
        aggregateFactors.intensity += factors.intensity * eventWeight;
        aggregateFactors.population += factors.population * eventWeight;
        aggregateFactors.trend += factors.trend * eventWeight;
        aggregateFactors.decay += factors.decay * eventWeight;
        
        // Add source info
        sources.push({
            name: event.source,
            confidence: confidence,
            timestamp: event.startedAt
        });
    }
    
    // Calculate final aggregate score
    decimal avgScore = totalWeight > 0.0d ? weightedScore / totalWeight : 0.0d;
    
    // Apply multi-source boost (more sources = higher confidence)
    decimal sourceBoost = math:min(20.0, <float>(events.length() - 1) * 5.0); // Up to 20 point boost
    decimal finalScore = avgScore + sourceBoost;
    
    // Normalize aggregate factors
    if totalWeight > 0.0d {
        aggregateFactors.baseType /= totalWeight;
        aggregateFactors.probability /= totalWeight;
        aggregateFactors.intensity /= totalWeight;
        aggregateFactors.population /= totalWeight;
        aggregateFactors.trend /= totalWeight;
        aggregateFactors.decay /= totalWeight;
    }
    
    int clampedScore = <int>math:max(0.0, math:min(100.0, <float>finalScore));
    
    return [clampedScore, aggregateFactors, sources];
}

// Score comparison for sorting alerts
public function compareAlertsByScore(Alert alert1, Alert alert2) returns int {
    if alert1.score > alert2.score {
        return 1;
    } else if alert1.score < alert2.score {
        return -1;
    } else {
        // If scores are equal, sort by issue time (newer first)
        if alert1.issuedAt[0] > alert2.issuedAt[0] {
            return 1;
        } else if alert1.issuedAt[0] < alert2.issuedAt[0] {
            return -1;
        } else {
            return 0;
        }
    }
}

// Validate severity scoring configuration
public function validateSeverityConfig(SeverityWeights weights, AlertThresholds thresholds) returns string[] {
    string[] errors = [];
    
    // Check weight sum (should be close to 1.0, allowing for some tolerance)
    decimal weightSum = weights.weightType + weights.weightProbability + weights.weightIntensity + 
                       weights.weightPopulation + weights.weightTrend + weights.weightDecay;
    
    if math:abs(<float>(weightSum - 1.0d)) > 0.1 {
        errors.push(string `Weight sum (${weightSum}) should be close to 1.0`);
    }
    
    // Check individual weights are non-negative
    if weights.weightType < 0.0d || weights.weightProbability < 0.0d || weights.weightIntensity < 0.0d ||
       weights.weightPopulation < 0.0d || weights.weightTrend < 0.0d || weights.weightDecay < 0.0d {
        errors.push("All weights must be non-negative");
    }
    
    // Check threshold ordering
    if thresholds.advisoryMin > thresholds.watchMin || thresholds.watchMin > thresholds.warningMin {
        errors.push("Thresholds must be in ascending order: advisory <= watch <= warning");
    }
    
    // Check threshold bounds
    if thresholds.advisoryMin < 0 || thresholds.warningMin > 100 {
        errors.push("Thresholds must be between 0 and 100");
    }
    
    return errors;
}

// Get scoring explanation for an alert
public function getScoreExplanation(ScoreFactors factors, SeverityWeights weights) returns string {
    string explanation = "Severity score breakdown:\n";
    
    explanation += string `• Type base: ${factors.baseType:%.1f} (weight: ${weights.weightType:%.1f})\n`;
    explanation += string `• Probability: ${factors.probability:%.1f} (weight: ${weights.weightProbability:%.1f})\n`;
    explanation += string `• Intensity: ${factors.intensity:%.1f} (weight: ${weights.weightIntensity:%.1f})\n`;
    explanation += string `• Population: ${factors.population:%.1f} (weight: ${weights.weightPopulation:%.1f})\n`;
    explanation += string `• Trend: ${factors.trend:%.1f} (weight: ${weights.weightTrend:%.1f})\n`;
    explanation += string `• Age decay: ${factors.decay:%.1f} (weight: ${weights.weightDecay:%.1f})\n`;
    
    decimal total = factors.baseType + factors.probability + factors.intensity + 
                    factors.population + factors.trend + factors.decay;
    explanation += string `Total: ${total:%.1f}`;
    
    return explanation;
}
