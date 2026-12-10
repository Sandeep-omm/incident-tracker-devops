package com.portfolio.incident_tracker;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;

class IncidentControllerTest {

    @Test
    void listsTheSampleIncident() {
        var incidents = new IncidentController().incidents();

        assertEquals(1, incidents.size());
        assertEquals("Example incident", incidents.get(0).title());
        assertEquals("OPEN", incidents.get(0).status());
    }
}
