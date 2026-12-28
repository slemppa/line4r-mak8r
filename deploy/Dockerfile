# paja-server. Rakennuskansio on repon juuri: docker build -f deploy/Dockerfile .
FROM node:22-bookworm-slim AS web
WORKDIR /web
COPY desktop/package.json desktop/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY desktop/index.html desktop/vite.config.ts desktop/tsconfig.json ./
COPY desktop/public public
COPY desktop/src src
RUN npm run build

FROM rust:1-bookworm AS build
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY crates crates
COPY desktop/src-tauri desktop/src-tauri
RUN cargo build --release --locked -p paja-server

FROM debian:bookworm-slim
# tzdata: ilman sitä päivät laskettaisiin UTC:ssä (palvelin ei silloin käynnisty).
RUN apt-get update && apt-get install -y --no-install-recommends tzdata && rm -rf /var/lib/apt/lists/*
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin paja
COPY --from=build /src/target/release/paja-server /usr/local/bin/paja-server
COPY --from=web /web/dist /usr/share/paja
USER paja
ENV PAJA_DB=/data/paja.sqlite PAJA_LISTEN=0.0.0.0:8421 PAJA_WEB=/usr/share/paja
EXPOSE 8421
CMD ["paja-server"]
