package kr.ssac.infra;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@Profile("postgres")
@RestController
@RequestMapping("/api/messages")
class MessageController {
    private final String url;
    private final String user;
    private final String password;

    MessageController(
            @Value("${DB_URL:jdbc:postgresql://127.0.0.1:5432/sesac_lab?connectTimeout=3&socketTimeout=5}") String url,
            @Value("${DB_USER:sesac_app}") String user,
            @Value("${DB_PASSWORD}") String password) {
        this.url = url;
        this.user = user;
        this.password = password;
    }

    @GetMapping
    List<Message> list() {
        try (var connection = connect();
             var statement = connection.prepareStatement(
                     "select body from public.infra_messages order by id desc limit 20");
             var rows = statement.executeQuery()) {
            var messages = new ArrayList<Message>();
            while (rows.next()) messages.add(new Message(rows.getString("body")));
            return messages;
        } catch (SQLException error) {
            throw unavailable(error);
        }
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    Message add(@RequestBody Message message) {
        String body = message.body() == null ? "" : message.body().strip();
        if (body.isEmpty() || body.length() > 140) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Use 1–140 characters.");
        }
        try (var connection = connect();
             var statement = connection.prepareStatement(
                     "insert into public.infra_messages (body) values (?)")) {
            statement.setString(1, body);
            statement.executeUpdate();
            return new Message(body);
        } catch (SQLException error) {
            throw unavailable(error);
        }
    }

    void checkDatabase() {
        try (var connection = connect();
             var statement = connection.prepareStatement("select id from public.infra_messages limit 1");
             var ignored = statement.executeQuery()) {
            // The PostgreSQL profile is healthy once the app can read its table.
        } catch (SQLException error) {
            throw unavailable(error);
        }
    }

    private Connection connect() throws SQLException {
        return DriverManager.getConnection(url, user, password);
    }

    private ResponseStatusException unavailable(SQLException cause) {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "Database unavailable", cause);
    }

    record Message(String body) {}
}
