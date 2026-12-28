# paja-server. Rakennuskansio on repon juuri: docker build -f deploy/Dockerfile .
FROM rust:1-bookworm AS build
WORKDIR /src
COPY . .
RUN cargo build --release --locked -p paja-server

FROM debian:bookworm-slim
# tzdata: ilman sitä päivät laskettaisiin UTC:ssä (palvelin ei silloin käynnisty).
RUN apt-get update && apt-get install -y --no-install-recommends tzdata && rm -rf /var/lib/apt/lists/*
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin paja
COPY --from=build /src/target/release/paja-server /usr/local/bin/paja-server
USER paja
ENV PAJA_DB=/data/paja.sqlite PAJA_LISTEN=0.0.0.0:8421
EXPOSE 8421
CMD ["paja-server"]
