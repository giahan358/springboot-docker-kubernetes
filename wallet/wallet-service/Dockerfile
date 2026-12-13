FROM eclipse-temurin:17-jre-alpine
COPY target/*.jar service.jar
CMD java ${JAVA_OPTS} -jar service.jar
