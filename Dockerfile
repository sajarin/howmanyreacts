# Build stage for Erlang/LFE
FROM erlang:26-alpine AS builder

RUN apk add --no-cache git

WORKDIR /build

# Install rebar3
RUN wget https://s3.amazonaws.com/rebar3/rebar3 && chmod +x rebar3 && mv rebar3 /usr/local/bin/

# Copy rebar files first for better caching
COPY rebar.config rebar.lock ./

# Fetch dependencies and compile deps
RUN rebar3 get-deps && rebar3 compile

# Copy source and compile app
COPY src/ ./src/
RUN rebar3 lfe compile

# Runtime stage - use Bun as base for faster JS execution
FROM oven/bun:1-alpine

# Install Erlang runtime
RUN apk add --no-cache erlang wget

WORKDIR /app

# Copy compiled Erlang app from builder
COPY --from=builder /build/_build /app/_build

# Copy camelcost (git submodule) and install deps
COPY camelcost/package.json camelcost/bun.lock* /app/camelcost/
WORKDIR /app/camelcost
RUN bun install --frozen-lockfile
COPY camelcost/src/ /app/camelcost/src/

WORKDIR /app

# Copy static files and precomputed cache
COPY priv/ /app/priv/

# Set environment
ENV PORT=8080

EXPOSE 8080

# Health check
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s \
  CMD wget -qO- http://localhost:8080/health || exit 1

# Start the application
CMD erl -pa _build/default/lib/*/ebin \
    -hmr_api port 8080 \
    -hmr_api camelcost_path '"/app/camelcost/src/port.js"' \
    -eval 'application:ensure_all_started(hmr_api).' \
    -noshell
