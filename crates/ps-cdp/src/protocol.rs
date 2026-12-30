use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::Duration;

use futures_util::{SinkExt, StreamExt};
use serde_json::{json, Value};
use tokio::sync::{broadcast, mpsc, oneshot, Mutex};
use tokio_tungstenite::tungstenite::Message;
use tokio_tungstenite::{connect_async, WebSocketStream};
use tokio_util::sync::CancellationToken;

use crate::CdpError;

#[derive(Debug, Clone)]
pub struct CdpEvent {
    pub session_id: Option<String>,
    pub method: String,
    pub params: Value,
}

type PendingMap = Arc<Mutex<HashMap<u64, oneshot::Sender<Result<Value, CdpError>>>>>;

/// Multiplexador JSON-RPC sobre uma única conexão WebSocket CDP com `sessionId` (flattened targets).
#[derive(Clone)]
pub struct CdpConnection {
    tx: mpsc::UnboundedSender<Message>,
    pending: PendingMap,
    next_id: Arc<AtomicU64>,
    events_tx: broadcast::Sender<CdpEvent>,
}

impl CdpConnection {
    pub async fn connect(ws_url: &str) -> Result<Self, CdpError> {
        let (ws_stream, _) = connect_async(ws_url)
            .await
            .map_err(|e| CdpError::WebSocket(e.to_string()))?;
        Ok(Self::from_stream(ws_stream))
    }

    fn from_stream<S>(stream: WebSocketStream<S>) -> Self
    where
        S: tokio::io::AsyncRead + tokio::io::AsyncWrite + Unpin + Send + 'static,
    {
        let (mut sink, mut source) = stream.split();
        let (tx, mut rx) = mpsc::unbounded_channel::<Message>();
        let pending: PendingMap = Arc::new(Mutex::new(HashMap::new()));
        let (events_tx, _) = broadcast::channel::<CdpEvent>(512);

        // Writer task
        tokio::spawn(async move {
            while let Some(msg) = rx.recv().await {
                if sink.send(msg).await.is_err() {
                    break;
                }
            }
        });

        // Reader task
        let pending_reader = Arc::clone(&pending);
        let events_reader = events_tx.clone();
        tokio::spawn(async move {
            while let Some(Ok(msg)) = source.next().await {
                let text = match msg {
                    Message::Text(t) => t.to_string(),
                    Message::Binary(b) => match String::from_utf8(b.to_vec()) {
                        Ok(s) => s,
                        Err(_) => continue,
                    },
                    Message::Close(_) => break,
                    _ => continue,
                };

                let Ok(value) = serde_json::from_str::<Value>(&text) else {
                    continue;
                };

                if let Some(id) = value.get("id").and_then(Value::as_u64) {
                    let responder = {
                        let mut map = pending_reader.lock().await;
                        map.remove(&id)
                    };
                    if let Some(resp_tx) = responder {
                        if let Some(err) = value.get("error") {
                            let msg = err
                                .get("message")
                                .and_then(Value::as_str)
                                .unwrap_or("Erro CDP desconhecido")
                                .to_string();
                            let _ = resp_tx.send(Err(CdpError::Protocol(msg)));
                        } else {
                            let result = value.get("result").cloned().unwrap_or(Value::Null);
                            let _ = resp_tx.send(Ok(result));
                        }
                    }
                } else if let Some(method) = value.get("method").and_then(Value::as_str) {
                    let session_id = value
                        .get("sessionId")
                        .and_then(Value::as_str)
                        .map(str::to_string);
                    let params = value.get("params").cloned().unwrap_or(Value::Null);
                    let _ = events_reader.send(CdpEvent {
                        session_id,
                        method: method.to_string(),
                        params,
                    });
                }
            }

            // Desbloqueia chamadas pendentes ao encerrar o socket.
            let mut map = pending_reader.lock().await;
            for (_, tx) in map.drain() {
                let _ = tx.send(Err(CdpError::Disconnected));
            }
        });

        Self {
            tx,
            pending,
            next_id: Arc::new(AtomicU64::new(1)),
            events_tx,
        }
    }

    pub fn subscribe(&self) -> broadcast::Receiver<CdpEvent> {
        self.events_tx.subscribe()
    }

    pub async fn send(
        &self,
        session_id: Option<&str>,
        method: &str,
        params: Value,
        timeout: Duration,
        cancel: Option<&CancellationToken>,
    ) -> Result<Value, CdpError> {
        let id = self.next_id.fetch_add(1, Ordering::Relaxed);
        let (resp_tx, resp_rx) = oneshot::channel();
        {
            let mut map = self.pending.lock().await;
            map.insert(id, resp_tx);
        }

        let mut payload = json!({
            "id": id,
            "method": method,
            "params": params,
        });
        if let Some(sid) = session_id {
            payload["sessionId"] = Value::String(sid.to_string());
        }

        let text = serde_json::to_string(&payload).map_err(|e| CdpError::Protocol(e.to_string()))?;
        if self.tx.send(Message::Text(text.into())).is_err() {
            self.pending.lock().await.remove(&id);
            return Err(CdpError::Disconnected);
        }

        let fut = async move {
            tokio::time::timeout(timeout, resp_rx)
                .await
                .map_err(|_| CdpError::Timeout(method.to_string()))?
                .map_err(|_| CdpError::Disconnected)?
        };

        let result = match cancel {
            Some(tok) => {
                tokio::select! {
                    res = fut => res,
                    _ = tok.cancelled() => {
                        self.pending.lock().await.remove(&id);
                        return Err(CdpError::Cancelled);
                    }
                }
            }
            None => fut.await,
        };

        if result.is_err() {
            self.pending.lock().await.remove(&id);
        }
        result
    }
}
