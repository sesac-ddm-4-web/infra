package kr.ssac.infra;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.ClassPathResource;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
class DemoController {
    private final String version;
    private final String dbLabel;
    private final ObjectProvider<MessageController> messages;

    DemoController(
            ObjectProvider<MessageController> messages,
            @Value("${DB_LABEL:}") String dbLabel) throws IOException {
        this.messages = messages;
        this.dbLabel = dbLabel.strip();
        var revision = new ClassPathResource("version.txt");
        version = revision.exists()
                ? revision.getContentAsString(StandardCharsets.UTF_8).strip()
                : "local";
    }

    @GetMapping("/api/hello")
    Map<String, String> hello() {
        var message = "Hello, SESAC! v1";
        if (dbLabel.isEmpty()) {
            return Map.of("message", message);
        }
        return Map.of("message", message, "dbLabel", dbLabel);
    }

    @GetMapping("/health")
    Map<String, String> health() {
        messages.ifAvailable(MessageController::checkDatabase);
        return Map.of("status", "UP");
    }

    @GetMapping(value = "/version", produces = MediaType.TEXT_PLAIN_VALUE)
    String version() {
        return version;
    }
}
