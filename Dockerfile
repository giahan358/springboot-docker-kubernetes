# syntax=docker/dockerfile:1
# Multi-stage Dockerfile dùng chung cho CẢ 4 service.
# Build context PHẢI là thư mục gốc của repo (vì các service phụ thuộc module common/auth/user/wallet).
#
#   docker build --build-arg MODULE=gateway/gateway-service -t kubepay.gateway:latest .

# ---------- Stage 1: build bằng Maven ----------
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /workspace
COPY . .

# Đường dẫn module cần build, ví dụ: gateway/gateway-service
ARG MODULE

# Chỉ dùng khi chuẩn bị demo Gateway; không sửa file HTML trong checkout.
ARG DEMO_VERSION=""
RUN if [ -n "$DEMO_VERSION" ]; then \
      test "$MODULE" = "gateway/gateway-service" && \
      case "$DEMO_VERSION" in v1|v2) ;; *) exit 1 ;; esac && \
      sed -i -E "s#<h2>Authentication[^<]*</h2>#<h2>Authentication $DEMO_VERSION</h2>#" \
        gateway/gateway-service/src/main/resources/static/index.html && \
      grep -q "<h2>Authentication $DEMO_VERSION</h2>" gateway/gateway-service/src/main/resources/static/index.html && \
      printf '%s\n' "$DEMO_VERSION" > gateway/gateway-service/src/main/resources/static/demo-version.txt; \
    fi

# -pl <module> -am : chỉ build module đó + các module nó phụ thuộc
# -Dmaven.gitcommitid.skip : trong container không có .git nên bỏ qua plugin git-commit-id
# --mount=type=cache : lưu cache ~/.m2 giữa các lần build (cần BuildKit - mặc định bật trên Docker Desktop)
RUN --mount=type=cache,target=/root/.m2 \
    mvn -B -pl ${MODULE} -am \
        -DskipTests -Djacoco.skip=true -Dmaven.gitcommitid.skip=true \
        package \
 && cp ${MODULE}/target/*.jar /workspace/app.jar

# JDK jar đọc được cả executable JAR có launch script; không phụ thuộc unzip trong JRE.
RUN if [ -n "$DEMO_VERSION" ]; then \
      mkdir /tmp/demo-check && cd /tmp/demo-check && \
      jar xf /workspace/app.jar BOOT-INF/classes/static/demo-version.txt && \
      test "$(cat BOOT-INF/classes/static/demo-version.txt)" = "$DEMO_VERSION"; \
    fi

# ---------- Stage 2: image chạy (chỉ có JRE + file jar) ----------
FROM eclipse-temurin:17-jre-alpine
ARG DEMO_VERSION=""
LABEL demo.kubepay.version="$DEMO_VERSION"
RUN addgroup -S app && adduser -S app -G app
USER app
WORKDIR /app
COPY --from=build /workspace/app.jar service.jar

# Dùng shell form để đọc được biến JAVA_OPTS; exec để java nhận tín hiệu SIGTERM (tắt pod êm)
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar service.jar"]
