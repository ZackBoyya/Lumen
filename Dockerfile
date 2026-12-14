# syntax=docker/dockerfile:1

FROM ubuntu:24.04 AS sdk

ENV DEBIAN_FRONTEND=noninteractive \
    FLUTTER_HOME=/opt/flutter \
    ANDROID_HOME=/opt/android-sdk \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    JAVA_HOME=/opt/java-21 \
    GRADLE_USER_HOME=/opt/gradle-cache

ENV PATH="${FLUTTER_HOME}/bin:${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${JAVA_HOME}/bin:${PATH}"

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    git \
    libglu1-mesa \
    openjdk-21-jdk-headless \
    unzip \
    xz-utils \
    zip \
    && rm -rf /var/lib/apt/lists/* \
    && ln -s "$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")" "${JAVA_HOME}"

# Install Android SDK matching Flutter 3.50.1 defaults (API 36)
RUN mkdir -p "${ANDROID_HOME}/cmdline-tools" \
    && curl -fsSL https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip -o /tmp/cmdline-tools.zip \
    && unzip -q /tmp/cmdline-tools.zip -d "${ANDROID_HOME}/cmdline-tools" \
    && mv "${ANDROID_HOME}/cmdline-tools/cmdline-tools" "${ANDROID_HOME}/cmdline-tools/latest" \
    && rm -f /tmp/cmdline-tools.zip \
    && yes | sdkmanager --licenses >/dev/null \
    && sdkmanager "platform-tools" "platforms;android-36" "platforms;android-35" "platforms;android-34" "build-tools;36.0.0" "cmake;3.22.1"

# Install pinned Flutter SDK
ARG FLUTTER_VERSION=3.50.1
RUN git clone --depth 1 --branch "${FLUTTER_VERSION}" https://github.com/flutter/flutter.git "${FLUTTER_HOME}" \
    && git config --global --add safe.directory "${FLUTTER_HOME}" \
    && flutter config --no-analytics \
    && flutter precache --android

WORKDIR /workspace

# Cache pub dependencies separately from application code
FROM sdk AS deps
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

FROM deps AS workspace
COPY . .
RUN flutter pub get --offline

FROM workspace AS test
RUN flutter test -r expanded && touch /tmp/.tests-passed

FROM workspace AS apk
SHELL ["/bin/bash", "-c"]
ARG APP_ENV=prod
ARG BUILD_NUMBER=1

# Gate APK build on passing unit/widget tests
COPY --from=test /tmp/.tests-passed /tmp/.tests-passed

RUN --mount=type=secret,id=key_properties,required=false \
    --mount=type=secret,id=keystore_jks,required=false \
    set -euo pipefail; \
    if [[ -s /run/secrets/key_properties && -s /run/secrets/keystore_jks ]]; then \
      cp /run/secrets/key_properties android/key.properties; \
      cp /run/secrets/keystore_jks android/app/lumen-release.jks; \
      echo "Using release keystore signing inside container."; \
    else \
      echo "No signing secrets provided; falling back to debug signing."; \
    fi; \
    printf 'flutter.sdk=%s\nsdk.dir=%s\n' "${FLUTTER_HOME}" "${ANDROID_HOME}" > android/local.properties; \
    APK_PREFIX="Lumen"; \
    if [[ "${APP_ENV,,}" == "uat" ]]; then \
      APK_PREFIX="Lumen-UAT"; \
    fi; \
    flutter build apk --release --no-pub --build-number="${BUILD_NUMBER}" --dart-define=APP_ENV="${APP_ENV}"; \
    flutter build apk --release --no-pub --split-per-abi --build-number="${BUILD_NUMBER}" --dart-define=APP_ENV="${APP_ENV}"; \
    mkdir -p /out; \
    cp build/app/outputs/flutter-apk/app-release.apk "/out/${APK_PREFIX}-universal.apk"; \
    cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "/out/${APK_PREFIX}-arm64-v8a.apk"; \
    rm -f android/key.properties android/app/lumen-release.jks

FROM scratch AS export
COPY --from=apk /out/ /
