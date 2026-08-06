use std::net::SocketAddr;
use std::sync::Arc;

use async_net::TcpStream;
use futures_rustls::client::TlsStream;
use futures_rustls::TlsConnector;
use futures_util::io::{ReadHalf, WriteHalf};
use futures_util::{AsyncReadExt, AsyncWriteExt};
use prost::Message;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::ring::default_provider;
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{ClientConfig, DigitallySignedStruct, Error as TlsError, SignatureScheme};
use smol::lock::Mutex;

use super::proto;
use super::{namespace::NamespaceUrn, Error, Payload};

/// Certificate verifier that accepts any certificate.
///
/// Cast devices use self-signed certificates, so the TLS connection is
/// established without any certificate validation.
#[derive(Debug)]
struct NoVerifier;

impl ServerCertVerifier for NoVerifier {
    fn verify_server_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, TlsError> {
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        _message: &[u8],
        _cert: &CertificateDer<'_>,
        _dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        Ok(HandshakeSignatureValid::assertion())
    }

    fn verify_tls13_signature(
        &self,
        _message: &[u8],
        _cert: &CertificateDer<'_>,
        _dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        Ok(HandshakeSignatureValid::assertion())
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        default_provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}

#[derive(Debug, Clone)]
pub struct Response {
    pub source_id: String,
    pub destination_id: String,
    // Probably not strictly necessary, since the namespace can be derived
    // using the payload, but this may not have any guarantee of correctness,
    // since the namespace may differ from the deserialized enum variant.
    pub namespace: NamespaceUrn,
    pub payload: Payload,
    // Part of the payload
    pub request_id: Option<u32>,
}

#[derive(Debug, Clone)]
pub struct Client {
    read_stream: Arc<Mutex<ReadHalf<TlsStream<TcpStream>>>>,
    write_stream: Arc<Mutex<WriteHalf<TlsStream<TcpStream>>>>,
}

impl Client {
    pub async fn connect(addr: &str) -> Result<Self, Error> {
        let addr = SocketAddr::new(addr.parse()?, 8009);

        // Cast devices are using self signed certs
        let config = ClientConfig::builder_with_provider(Arc::new(default_provider()))
            .with_safe_default_protocol_versions()?
            .dangerous()
            .with_custom_certificate_verifier(Arc::new(NoVerifier))
            .with_no_client_auth();
        let tls_connector = TlsConnector::from(Arc::new(config));
        let tcp_stream = TcpStream::connect(&addr).await?;

        // The certificate is not validated, so the IP address is enough
        let tls_stream = tls_connector
            .connect(ServerName::IpAddress(addr.ip().into()), tcp_stream)
            .await?;

        let (read_stream, write_stream) = tls_stream.split();

        Ok(Self {
            read_stream: Arc::new(Mutex::new(read_stream)),
            write_stream: Arc::new(Mutex::new(write_stream)),
        })
    }

    pub async fn receive(&self) -> Result<Response, Error> {
        let mut read_stream = self.read_stream.lock().await;

        // The first package is a u32 specifying the packet length....
        let mut buf: [u8; 4] = [0; 4];
        read_stream.read_exact(&mut buf).await?;
        let len = u32::from_be_bytes(buf);

        // ... then get the actual package with the specified length
        let mut buf: Vec<u8> = vec![0; len as usize];
        read_stream.read_exact(&mut buf).await?;

        let msg: proto::CastMessage = proto::CastMessage::decode(&buf[..])?;
        let ns: NamespaceUrn = msg.namespace.parse().unwrap();
        let mut pl: PayloadData = serde_json::from_str(msg.payload_utf8())?;

        if let Payload::Custom(u) = &mut pl.data {
            u.namespace = ns.clone();
        };

        debug!(
            "[RECV] {} -> {} | Namespace: {:?} | Request: {:?}",
            msg.source_id, msg.destination_id, ns, pl.request_id
        );
        debug!("       {:#?}", pl);
        Ok(Response {
            source_id: msg.source_id,
            destination_id: msg.destination_id,
            namespace: ns,
            payload: pl.data,
            request_id: pl.request_id,
        })
    }

    pub async fn send<P: Into<Payload>>(
        &self,
        destination_id: String,
        payload: P,
        request_id: Option<u32>,
    ) -> Result<(), Error> {
        let payload: Payload = payload.into();
        let payload_data = PayloadData {
            request_id,
            data: payload.clone(),
        };

        let payload_json = serde_json::to_string(&payload_data).unwrap();
        let msg = proto::CastMessage {
            protocol_version: proto::cast_message::ProtocolVersion::Castv210.into(),
            source_id: "sender-0".into(),
            destination_id,
            namespace: payload.namespace().to_string(),
            payload_type: proto::cast_message::PayloadType::String.into(),
            payload_utf8: Some(payload_json.clone()),
            payload_binary: None,
            continued: None,
            remaining_length: None,
        };

        debug!(
            "[SEND] {} -> {} | Namespace: {:?} | Request: {:?}",
            msg.source_id,
            msg.destination_id,
            payload.namespace(),
            request_id,
        );
        debug!("       {}", payload_json);

        let mut write_stream = self.write_stream.lock().await;
        let len: u32 = msg.encoded_len().try_into().unwrap();

        // First send package length
        write_stream.write_all(&len.to_be_bytes()).await?;

        // Then the actual package
        write_stream.write_all(&msg.encode_to_vec()).await?;

        Ok(())
    }
}

#[derive(Serialize, Deserialize, Debug)]
#[serde(rename_all = "camelCase")]
struct PayloadData {
    #[serde(skip_serializing_if = "Option::is_none")]
    request_id: Option<u32>,
    #[serde(flatten)]
    data: Payload,
}
