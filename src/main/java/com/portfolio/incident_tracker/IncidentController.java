package com.portfolio.incident_tracker;

import java.util.List;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
class IncidentController {
    record Incident(int id, String title, String status) {}

    @GetMapping("/incidents")
    List<Incident> incidents() {
        return List.of(new Incident(1, "Example incident", "OPEN"));
    }
}
