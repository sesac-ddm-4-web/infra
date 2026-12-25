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
# Use the same public RDS CA bundle as the database bootstrap script.
COPY --chmod=0444 labs/03-ecs/rds-ca-bundle.crt /opt/rds/ca.pem
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
