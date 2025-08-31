FROM ballerina/ballerina:2201.8.6

WORKDIR /app

# Copy Ballerina configuration
COPY Ballerina.toml .
COPY Dependencies.toml .

# Copy source code
COPY src/ ./src/
COPY config/ ./config/
COPY seed/ ./seed/

# Copy static web assets
COPY src/web/static/ ./web/

# Build the application
RUN bal build

# Expose ports
EXPOSE 8080 8081

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
    CMD curl -f http://localhost:8080/healthz || exit 1

# Run the application
CMD ["bal", "run", "target/bin/climatedesk.jar"]
