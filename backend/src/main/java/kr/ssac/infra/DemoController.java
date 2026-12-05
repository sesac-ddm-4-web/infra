package kr.ssac.infra;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Map;

import org.springframework.core.io.ClassPathResource;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
class DemoController {
    private final String version;

    DemoController() throws IOException {
        var revision = new ClassPathResource("version.txt");
        version = revision.exists()
                ? revision.getContentAsString(StandardCharsets.UTF_8).strip()
                : "local";
    }

    @GetMapping("/")
    Map<String, String> hello() {
        return Map.of("message", "Hello, SESAC! v1");
    }

    @GetMapping("/health")
    Map<String, String> health() {
        return Map.of("status", "UP");
    }

    @GetMapping(value = "/version", produces = MediaType.TEXT_PLAIN_VALUE)
    String version() {
        return version;
    }
}
