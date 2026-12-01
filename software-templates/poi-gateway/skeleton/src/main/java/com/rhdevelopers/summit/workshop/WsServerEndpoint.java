package com.rhdevelopers.summit.workshop;

import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.websocket.EncodeException;
import jakarta.websocket.Encoder;
import jakarta.websocket.EndpointConfig;
import jakarta.websocket.OnClose;
import jakarta.websocket.OnError;
import jakarta.websocket.OnMessage;
import jakarta.websocket.OnOpen;
import jakarta.websocket.Session;
import jakarta.websocket.server.ServerEndpoint;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

import com.rhdevelopers.summit.workshop.BackendRegistry.RegistryEventType;

import io.quarkus.logging.Log;
import io.quarkus.runtime.Startup;

@Startup
@ApplicationScoped
@ServerEndpoint(
	value = "/ws-server-endpoint",
	encoders = {WsServerEndpoint.BackendChangeEventEncoder.class}
)
public class WsServerEndpoint {

	private Map<String,Session> sessions = new ConcurrentHashMap<>();

	private BackendRegistry backendRegistry;

	public static record BackendChangeEvent(RegistryEventType eventType, BackendRegistry.Backend backendInfo) {};
	
	public static class BackendChangeEventEncoder implements Encoder.Text<BackendChangeEvent> {

		private static ObjectMapper OBJECT_MAPPER = new JsonMapper();

		@Override
		public void init(EndpointConfig config) { }

		@Override
		public void destroy() {}

		@Override
		public String encode(BackendChangeEvent object) throws EncodeException {
			try {
				return OBJECT_MAPPER.writeValueAsString(object);
			} catch (JacksonException e) {
				Log.errorv("failed to encode BackendChangeEvent: {0}",e.getMessage());
			}
			return null;
		}

	}

	public WsServerEndpoint(BackendRegistry backendRegistry) {
		this.backendRegistry = backendRegistry;
	}

	@OnOpen
	public void onOpen(Session session) {
		Log.debugv("client connected with id: {0}",session.getId());
		sessions.put(session.getId(),session);
		Log.debugv("number of currently connected clients: {0}",sessions.size());
		sendBackendInfos(session);
	}
 
	@OnError
	public void onError(Session session, Throwable error) {
		Log.errorv("ws communication error for session id {0}:{1}",session.getId(),error.getMessage());
	}

	@OnClose
	public void onClose(Session session) {
		Log.debugv("client disconnected with id: {0}",session.getId());
		sessions.remove(session.getId());
		Log.debugv("number of currently connected clients: {0}",sessions.size());
	}

	@OnMessage
	public void onMessage(String message) {
		Log.debugv("received: {0} -> noop for server endpoint",message);
	}

	public void broadcastBackendChangeNotification(RegistryEventType eventType, BackendRegistry.Backend backendInfo) {
		Log.debugv("notify {0} clients about backend changes",sessions.size());
        sessions.values().forEach(s -> {
			var message = new BackendChangeEvent(eventType, backendInfo);
			Log.debugv("sending {0} to connected client id: {1}",message,s.getId());
            s.getAsyncRemote().sendObject(message, result ->  {
                if (result.getException() != null) {
                    Log.errorv("ws communication error: {0}",result.getException());
                }
            });
        });
	}

	public void sendBackendInfos(Session session) {
		var backends = backendRegistry.getAllRegisteredBackends();
		if(backends.isEmpty()) {
			Log.debug("currently no available backends... stay tuned");
			return;
		}
		Log.debugv("notify client id {0} about {1} registered backend(s)",session.getId(),backends.size());
		backends.entrySet().forEach(e -> {
			var message = new BackendChangeEvent(RegistryEventType.REGISTERED,e.getValue().backendInfo());
			Log.debugv("sending backend info: {0}",message);
			session.getAsyncRemote().sendObject(message, result ->  {
                if (result.getException() != null) {
					Log.errorv("ws communication error: {0}",result.getException());
                }
            });
		});
	}
    
}
