# syntax=docker/dockerfile:1
FROM eclipse-temurin:21-jdk-jammy AS build
WORKDIR /src

# The app packages the same static frontend as the day-one JAR.
COPY backend/ backend/
COPY frontend/ frontend/
WORKDIR /src/backend
ARG APP_REVISION=local
RUN ./gradlew --no-daemon "-PappRevision=${APP_REVISION}" test bootJar

FROM eclipse-temurin:21-jre-jammy
WORKDIR /app
COPY --from=build --chown=10001:10001 /src/backend/build/libs/app.jar /app/app.jar
# Public AWS CA bundle. No database credentials are built into the image.
RUN install -d -m 0755 /opt/rds
ADD --chmod=0444 --checksum=sha256:90a6f1a7978a1b1b096dca6c57511ca48d3b8cf052f8e704baf358f34ea2f21b https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem /opt/rds/ca.pem
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
