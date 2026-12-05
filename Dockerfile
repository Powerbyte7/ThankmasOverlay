# docker build -t thankmasoverlay:scratch -f Dockerfile . && docker run -ti --rm thankmasoverlay:scratch
# docker build -t thankmasoverlay:scratch -f Dockerfile . && docker run -d --restart unless-stopped -p 8081:8080 --name thankmasoverlay thankmasoverlay:scratch --env-file .env

####################################################################################################
## Dependency build
####################################################################################################
FROM rust:alpine AS deps

RUN apk update && \
    apk upgrade --no-cache && \
    apk add --no-cache pkgconf lld musl musl-dev clang git make ca-certificates

WORKDIR /app

# Copy only manifests first so dependency resolution can be cached.
# If you have a workspace, you may need to COPY member Cargo.toml files too.
COPY ./rest/Cargo.toml ./rest/Cargo.toml
COPY ./rest/Cargo.lock ./rest/Cargo.lock
COPY ./tiltify ./tiltify

WORKDIR /app/rest

# Create a minimal src so cargo can resolve/build dependencies once.
RUN mkdir src && \
    echo 'fn main() {println!("Dockerfile broken! Cargo did not recompile :(");panic!();}' > src/main.rs && \
    cargo build --release && \
    rm -rf src

####################################################################################################
## Build
####################################################################################################
FROM deps AS builder

WORKDIR /app
COPY . ./

WORKDIR /app/rest

# For some reason, cargo does not consider main.rs as changed unless we force this update.
# Spent a lot of time debugging only to find out cargo wasn't recompiling anything...
# It may be worth investigating a better fix someday, maybe cargo-chef? More info: 
# https://doc.rust-lang.org/stable/nightly-rustc/cargo/core/compiler/fingerprint/index.html
RUN touch src/main.rs 

RUN cargo build --release

####################################################################################################
## This stage is used to get the correct files into the final image
####################################################################################################
FROM alpine:latest AS files

RUN apk update && \
    apk upgrade --no-cache && \
    apk add --no-cache ca-certificates mailcap tzdata

RUN update-ca-certificates

ENV USER=myip
ENV UID=10001
RUN adduser \
    --disabled-password \
    --gecos "" \
    --home "/nonexistent" \
    --shell "/sbin/nologin" \
    --no-create-home \
    --uid "${UID}" \
    "${USER}"

####################################################################################################
## Final image
####################################################################################################
FROM scratch

COPY --chmod=+X+r-w --from=files \
    /etc/passwd \
    /etc/group \
    /etc/mime.types \
    /etc/

COPY --from=files --chmod=+X+r-w /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=files --chmod=+X+r-w /usr/share/zoneinfo /usr/share/zoneinfo

COPY --from=builder /app/rest/target/release/rest /bin/rest
COPY --chmod=+X+r-w ./rest/overlay /app/overlay

USER myip:myip
WORKDIR /app

ENTRYPOINT ["/bin/rest"]
