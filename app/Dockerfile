# FinGuard - Multi-stage Docker build for security and size optimization
# =====================================================================
# Stage 1: Builder - Install dependencies
# =====================================================================
FROM python:3.12-slim AS builder

# Security: Upgrade OS packages to patch vulnerabilities, then install build deps
RUN apt-get update \
    && apt-get upgrade -y \
    && apt-get install -y --no-install-recommends gcc \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Security: Create non-root user
RUN groupadd -r appgroup && useradd -r -g appgroup -d /app -s /sbin/nologin appuser

# Set working directory
WORKDIR /app

# Copy requirements first for better layer caching
COPY requirements.txt .

# Install Python dependencies to /install
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# =====================================================================
# Stage 2: Runtime - Distroless (minimal attack surface, no OS vulns)
# =====================================================================
# Using Google's distroless Python image - no shell, no package manager, minimal CVEs
# nonroot is the standard moving tag tracking current Distroless build
FROM gcr.io/distroless/python3-debian12:nonroot AS runtime

# Set working directory
WORKDIR /app

# Copy installed packages from builder
COPY --from=builder /install /usr/local

# Copy application code
COPY --chown=nonroot:nonroot app.py .

# Expose port
EXPOSE 8080

# Health check using Python (distroless has no shell, use exec form)
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:8080/health')"]

# Environment variables
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PORT=8080

# Run with gunicorn for production (distroless entrypoint is python, use -m module form)
CMD ["-m", "gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "--timeout", "60", "app:app"]