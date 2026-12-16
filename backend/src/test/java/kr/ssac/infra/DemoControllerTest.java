package kr.ssac.infra;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.web.servlet.context.ServletWebServerApplicationContext;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class DemoControllerTest {
    private static final HttpClient HTTP = HttpClient.newHttpClient();
    private static final ObjectMapper JSON = new ObjectMapper();
    private static ServletWebServerApplicationContext app;

    @BeforeAll
    static void start() {
        app = (ServletWebServerApplicationContext) SpringApplication.run(
                InfraApplication.class, "--server.port=0", "--server.address=127.0.0.1");
    }

    @AfterAll
    static void stop() {
        if (app != null) app.close();
    }

    @Test
    void returnsTheReleaseGreeting() throws Exception {
        var response = get("/api/hello");
        assertEquals(200, response.statusCode());
        assertTrue(JSON.readTree(response.body()).path("message").asText()
                .matches("Hello, SESAC! v[0-9]+"));
    }

    @Test
    void servesTheSameUiInSpringModeWithoutADatabase() throws Exception {
        var page = get("/");
        assertEquals(200, page.statusCode());
        assertTrue(page.body().contains("id=\"message-form\""));
        assertTrue(get("/config.js").body().contains("target = \"spring\""));
        assertEquals(404, get("/api/messages").statusCode());
    }

    @Test
    void exposesHealthAndBuildRevision() throws Exception {
        var health = get("/health");
        assertEquals(200, health.statusCode());
        assertEquals("UP", JSON.readTree(health.body()).path("status").asText());

        var version = get("/version");
        assertEquals(200, version.statusCode());
        assertTrue(version.headers().firstValue("Content-Type").orElse("").startsWith("text/plain"));
        assertTrue(version.body().matches("local|[0-9a-f]{40}"));
    }

    private static HttpResponse<String> get(String path) throws Exception {
        var url = URI.create("http://127.0.0.1:" + app.getWebServer().getPort() + path);
        return HTTP.send(HttpRequest.newBuilder(url).GET().build(), HttpResponse.BodyHandlers.ofString());
    }
}
