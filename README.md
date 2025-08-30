# ClimateDesk — Hyper-Local Hazard Alert Mesh

A real-time climate hazard monitoring and alerting system that aggregates multiple data feeds, performs intelligent deduplication and severity scoring, and delivers targeted advisories via SMS, Telegram, and IVR across micro-areas.

## Architecture Overview

```
┌─────────────────┐    ┌──────────────────┐    ┌─────────────────────┐
│   Data Sources  │───▶│  Ingestion       │───▶│   Normalization     │
│  • Weather APIs │    │  • HTTP Fetcher  │    │  • Units/TZ Std     │
│  • Flood Feeds  │    │  • Dry-run Seeds │    │  • Type Mapping     │
│  • AQI Sensors  │    │  • Schedulers    │    │  • Geo Hashing      │
│  • Official     │    └──────────────────┘    └─────────────────────┘
└─────────────────┘                                        │
                                                           ▼
┌─────────────────┐    ┌──────────────────┐    ┌─────────────────────┐
│   Delivery      │◀───│  Alert Engine    │◀───│  Dedupe & Scoring   │
│  • SMS (Twilio) │    │  • Severity Rank │    │  • Signature Match  │
│  • Telegram Bot │    │  • Area Lookup   │    │  • Text Similarity  │
│  • IVR Stub     │    │  • Multi-lang    │    │  • Priority Calc    │
└─────────────────┘    └──────────────────┘    └─────────────────────┘
                                  │
                                  ▼
┌─────────────────┐    ┌──────────────────┐    ┌─────────────────────┐
│    Dashboard    │◀───│   REST API       │    │    WebSocket        │
│  • Live Map     │    │  • /v1/alerts    │    │  • Live Updates     │
│  • Alert List   │    │  • /v1/areas     │    │  • Area Filtering   │
│  • Dry-run UI   │    │  • OIDC Auth     │    │  • JSON Streaming   │
└─────────────────┘    └──────────────────┘    └─────────────────────┘
```

## Features

- **Multi-Source Ingestion**: Weather APIs, flood sensors, AQI feeds, official bulletins
- **Intelligent Deduplication**: Signature-based + text similarity matching
- **Transparent Severity Scoring**: Population, intensity, probability, and trend factors
- **Multi-Channel Delivery**: SMS, Telegram, IVR with language fallback (EN/SI/TA)
- **Micro-Area Precision**: Geohash-based location mapping with city ward granularity
- **Real-Time Streaming**: WebSocket API for live dashboard updates
- **Role-Based Security**: OIDC authentication with public/official/NGO roles
- **Dry-Run Mode**: Replay historical scenarios for demos and testing

## Quick Start

### 1. Setup Environment

```bash
cp .env.example .env
# Edit .env with your credentials (Telegram bot token, OIDC settings, etc.)
```

### 2. Start Services

```bash
docker compose up -d --build
```

### 3. Initialize Database

```bash
make migrate  # Run SQL migrations
make seed     # Load demo areas and test data
```

### 4. Access Dashboard

Open http://localhost:8080/web for the live dashboard.

### 5. Test Dry-Run Scenarios

```bash
# Trigger a cloudburst scenario
curl -X POST http://localhost:8080/v1/dryrun/cloudburst

# Watch alerts populate in dashboard or via API
curl http://localhost:8080/v1/alerts
```

## API Reference

### REST Endpoints

- `GET /v1/areas` - List monitored areas
- `GET /v1/alerts?areaId=&since=&level>=&type=` - Query alerts
- `GET /v1/alerts/{id}` - Get specific alert
- `POST /v1/alerts` - Manual alert creation (requires auth)
- `POST /v1/dryrun/{scenario}` - Trigger test scenario (requires auth)
- `GET /healthz` - Health check

### WebSocket Stream

- `GET /v1/alerts/stream?areaId=...` - Live alert updates

### Authentication

Most endpoints are public-read. Write operations require OIDC bearer tokens:

```bash
curl -H "Authorization: Bearer YOUR_TOKEN" \
     -X POST http://localhost:8080/v1/alerts \
     -d '{"type":"FLOOD","areaId":"LK-CMB-001",...}'
```

## Severity Scoring

Alerts are scored 0-100 using transparent factors:

```
score = Base(type) + Probability + Intensity + Population + Trend - Age_decay

Levels:
• 0-39:  Advisory (Blue)
• 40-69: Watch (Yellow)
• 70-100: Warning (Red)
```

Factor breakdown is stored with each alert and visible in the dashboard.

## Deduplication Logic

Events are merged when they share:

1. **Signature Match**: `type:geohash_p6:timeBucket(30min)`
2. **Text Similarity**: Jaccard/cosine > 0.8 on tokenized content

Official sources take precedence during conflicts.

## Language Support

Messages support English (en), Sinhala (si), and Tamil (ta) with automatic fallback:
`user_preference → city_default → english`

## WSO2 API Manager Integration

1. Import `openapi/climatedesk.yaml` into WSO2 APIM
2. Configure throttling tiers:
   - **Free Tier**: 100 req/min for public endpoints
   - **Gold Tier**: 1000 req/min for authenticated users
3. Map OIDC scopes to roles:
   - `climate:read` → public access
   - `climate:write` → official/ngo roles

## Asgardeo OIDC Setup

1. Create application in Asgardeo console
2. Configure these settings in `.env`:
   ```
   OIDC_ISSUER_URL=https://<tenant>.asgardeo.io/t/<org>/
   OIDC_JWKS_URL=https://<tenant>.asgardeo.io/t/<org>/oauth2/jwks
   OIDC_CLIENT_ID=your_client_id
   ```
3. Add custom claims for `role` attribute
4. Configure redirect URIs for your domain

## Choreo Deployment

For WSO2 Choreo platform deployment:

| Environment Variable | Description         | Example                             |
| -------------------- | ------------------- | ----------------------------------- |
| `APP_PORT`           | HTTP server port    | `8080`                              |
| `PG_HOST`            | PostgreSQL hostname | `postgres.internal`                 |
| `OIDC_ISSUER_URL`    | OIDC provider URL   | `https://tenant.asgardeo.io/t/org/` |

Health endpoint `/healthz` provides readiness checks for container orchestration.

## Development

### Available Make Targets

```bash
make dev         # Run with live reload
make migrate     # Apply database migrations
make seed        # Load test data
make test        # Run unit + integration tests
make logs        # Tail application logs
make down        # Stop all containers
```

### Running Tests

```bash
# Unit tests
bal test

# Integration test (requires running services)
make test
```

## Message Channels

### SMS Configuration

Set feature flag and provider credentials:

```bash
FEATURE_SMS=true
TWILIO_ACCOUNT_SID=your_sid
TWILIO_AUTH_TOKEN=your_token
TWILIO_FROM=+1234567890
```

### Telegram Bot

1. Create bot via @BotFather
2. Set token in `.env`:
   ```
   FEATURE_TELEGRAM=true
   TELEGRAM_BOT_TOKEN=123456:ABC-DEF...
   ```

### IVR Stub

Generates TTS mp3 links for demonstration:

```bash
FEATURE_IVR_STUB=true
```

## Privacy & Compliance

- Stores only necessary contact information for alert delivery
- Users can opt-out by contacting admin or via Telegram `/stop` command
- All timestamps stored in UTC with original timezone preserved
- Personal data encrypted at rest and in transit

## Contributing

1. Fork the repository
2. Create feature branch (`git checkout -b feature/amazing-feature`)
3. Commit changes (`git commit -m 'Add amazing feature'`)
4. Push to branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## License

MIT License - see [LICENSE](LICENSE) file for details.

## Support

For issues and questions:

- Create GitHub issue for bugs/features
- Check logs via `make logs` for troubleshooting
- Verify health status at `/healthz` endpoint
