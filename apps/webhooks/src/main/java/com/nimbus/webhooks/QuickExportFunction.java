package com.nimbus.webhooks;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.microsoft.azure.functions.ExecutionContext;
import com.microsoft.azure.functions.HttpMethod;
import com.microsoft.azure.functions.HttpRequestMessage;
import com.microsoft.azure.functions.HttpResponseMessage;
import com.microsoft.azure.functions.HttpStatus;
import com.microsoft.azure.functions.annotation.AuthorizationLevel;
import com.microsoft.azure.functions.annotation.FunctionName;
import com.microsoft.azure.functions.annotation.HttpTrigger;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/**
 * Quick merchant export - INTENTIONALLY EXPOSED via an unauthenticated Azure Function
 * HTTP Trigger (AuthorizationLevel.ANONYMOUS). SYNTHETIC DEMO DATA ONLY.
 */
public class QuickExportFunction {

    private static final ObjectMapper MAPPER = new ObjectMapper();

    private static final List<Map<String, String>> MERCHANTS = List.of(
        Map.of("merchant_id", "MRC-1001", "name", "Synthetic Coffee Co", "mcc", "5814", "settlement_acct", "XXXX-1111"),
        Map.of("merchant_id", "MRC-1002", "name", "Demo Books Ltd", "mcc", "5942", "settlement_acct", "XXXX-2222"),
        Map.of("merchant_id", "MRC-1003", "name", "Fake Fuel Stop", "mcc", "5541", "settlement_acct", "XXXX-3333")
    );

    @FunctionName("quick-export")
    public HttpResponseMessage run(
        @HttpTrigger(
            name = "req",
            methods = {HttpMethod.GET},
            route = "quick-export",
            authLevel = AuthorizationLevel.ANONYMOUS
        ) HttpRequestMessage<Optional<String>> request,
        final ExecutionContext context
    ) {
        try {
            Map<String, Object> payload = new LinkedHashMap<>();
            payload.put("data_class", "SYNTHETIC");
            payload.put("auth", "ANONYMOUS");
            payload.put("cloud", "azure");
            payload.put("runtime", "java21");
            payload.put("merchants", MERCHANTS);

            return request.createResponseBuilder(HttpStatus.OK)
                .header("Content-Type", "application/json")
                .body(MAPPER.writeValueAsString(payload))
                .build();
        } catch (Exception e) {
            return request.createResponseBuilder(HttpStatus.INTERNAL_SERVER_ERROR)
                .header("Content-Type", "application/json")
                .body("{\"error\":\"serialization failed\"}")
                .build();
        }
    }
}
