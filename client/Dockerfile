# syntax=docker/dockerfile:1

# ---------- Stage 1: build the React app ----------
# Pinned Node LTS on Alpine. Bump together with the nginx tag below.
FROM node:24.22.3-alpine3.24 AS build
WORKDIR /app

# Install dependencies first so Docker can cache this layer.
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

COPY public ./public
COPY src ./src

# Public, build-time values. Passed with --build-arg from GitHub variables.
# They are baked into the JavaScript bundle, so never pass real secrets here.
# The two ARGs Semgrep flags below are public Firebase identifiers, not secrets.
ARG REACT_APP_BACKEND_URL
# nosemgrep: dockerfile.security.secret-in-build-arg
ARG REACT_APP_FIREBASE_API_KEY
# nosemgrep: dockerfile.security.secret-in-build-arg
ARG REACT_APP_FIREBASE_AUTH_DOMAIN
ARG REACT_APP_FIREBASE_PROJECT_ID
ARG REACT_APP_FIREBASE_STORAGE_BUCKET
ARG REACT_APP_FIREBASE_MESSAGING_SENDER_ID
ARG REACT_APP_FIREBASE_APP_ID
ENV REACT_APP_BACKEND_URL=$REACT_APP_BACKEND_URL \
    REACT_APP_FIREBASE_API_KEY=$REACT_APP_FIREBASE_API_KEY \
    REACT_APP_FIREBASE_AUTH_DOMAIN=$REACT_APP_FIREBASE_AUTH_DOMAIN \
    REACT_APP_FIREBASE_PROJECT_ID=$REACT_APP_FIREBASE_PROJECT_ID \
    REACT_APP_FIREBASE_STORAGE_BUCKET=$REACT_APP_FIREBASE_STORAGE_BUCKET \
    REACT_APP_FIREBASE_MESSAGING_SENDER_ID=$REACT_APP_FIREBASE_MESSAGING_SENDER_ID \
    REACT_APP_FIREBASE_APP_ID=$REACT_APP_FIREBASE_APP_ID

RUN npm run build

# ---------- Stage 2: serve with non-root nginx ----------
# Only the static build output reaches this stage: no Node, no npm, no source.
FROM nginxinc/nginx-unprivileged:1.31-alpine3.24

# Pull in OS security fixes that are newer than the base image (Trivy flagged
# musl, zlib, libxml2, libexpat, curl and others). Root is needed only for this
# one step, then the container goes back to the non-root user below.
USER root
RUN apk upgrade --no-cache

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build --chown=101:101 /app/build /usr/share/nginx/html

# 101 is the "nginx" user in this image. Never root.
USER 101
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/healthz || exit 1