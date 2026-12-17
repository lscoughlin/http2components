---
license: Apache-2.0 OR (LGPL-2.1-only WITH Independent-modules-exception)
copyright: Copyright 2026 Liam Seamus Coughlin
title: "Messages"
aliases:
  - "messages"
tags:
  - http2client
  - design
  - api
status: done
up: "[http2components](../../README.md)"
related:
  - "[client-api](client-api.md)"
  - "[protocol](protocol.md)"
  - "[open-questions](open-questions.md)"
updated: 2026-10-13
notes:
  - IHttpBodyStream inherits GetStream and GetStreamReader from IBodyReader.
  - Imported from http2client/doc/design/messages.md at the source commit recorded in the source inventory.
  - A request body can come from a producer. The client runs the producer on the thread of the call.
primary_types:
  - IBodyProducer
  - IBodyChunkSink
  - BodyWriterFromStream
---

# Messages

## HttpResponse

`IHttpResponse` and `IResponseReader<T>` live in `client/src/Http2.Client.Messages.pas`;
`IHttpBodyStream` lives in `client/src/Http2.Client.Stream.pas` (it is wired to the
HTTP/2 lease). `Http2.Client.Messages` exists as a separate, transport-neutral unit
so a second codec (the HTTP/1.1 fallback in `client/src/Http2.Client.Http1.pas`) can
implement `IHttpResponse` without depending on `Http2.Client` — which would
be circular, since the client uses the codec to send.

```pascal
// client/src/Http2.Client.Messages.pas
type
  IHttpResponse = interface
    ['{8B1C2D3E-4F50-4A61-9C72-0123456789AB}']
    function GetStatusCode: LongInt;
    function GetHeaders: IHttpHeaders;
    function GetBody: IHttpBodyStream;
    property StatusCode: LongInt read GetStatusCode;
    property Headers: IHttpHeaders read GetHeaders;
    property Body: IHttpBodyStream read GetBody;
  end;

// client/src/Http2.Client.Stream.Types.pas
type
  IHttpBodyStream = interface(IBodyReader)
    // Read (inherited) blocks until bytes are available or END_STREAM. The
    // Read that observes EOF returns 0, and every later Read returns 0 too.
    /// true once END_STREAM (or a bodyless response) is observed and any
    /// buffered bytes are exhausted
    function Eof: Boolean;
  end;
```

`IBodyReader` is declared in `Http2.Common.Body`. It gives `Read` and
`ReadChunk(const ABuffer: TStream): Boolean`. `ReadChunk` appends the next chunk
to the buffer and returns True. It returns False when the body has ended, and the
octets of that last call are the last chunk. A chunk of `ReadChunk` is one `Read`
of at most 16384 octets (see [body](../common/body.md)).

`IHttpBodyStream` inherits `GetStream` and `GetStreamReader` from `IBodyReader`.
The stream that `GetStream` gives is a read-only, non-seekable `TStream` over the
body, and it is for one pass. The caller owns the result. The client body classes
derive from `TBodyReaderBase`, so they give the two methods without more code.

`Http2.Client.Messages` also re-exports `TClearTextPolicy`, `TNegotiatedProtocol`,
and `ICleartextSocketFactory` as aliases of the types declared in
`Http2.Client.Tls` (they cannot live here, or `Http2.Client.Tls` would need this unit
while this unit needs `Http2.Client.Tls` for `IHttp2Socket`).

The generic read helper (as described in the syntax note below) maps a response body to
a `T`:

```pascal
// client/src/Http2.Client.Messages.pas
{$mode delphi}
type
  IResponseReader<T> = interface
    function Read(const AResponse: IHttpResponse): T;
  end;

// client/src/Http2.Client.pas
type
  TResponseReader<T> = class(TInterfacedObject, IResponseReader<T>)
  public
    function Read(const AResponse: IHttpResponse): T; overload;
    function Read(const AResponse: IHttpResponse;
      const AMaxBytes: Int64): T; overload;
    class procedure Read(const AResponse: IHttpResponse;
      out AValue: T); overload; static;
    class procedure Read(const AResponse: IHttpResponse;
      const AMaxBytes: Int64; out AValue: T); overload; static;
  end;
```

`THttpResponse` owns the stream lease and the connection references that keep
the body usable. `TGuardedBody` holds weak references to that state. The caller
retains the `IHttpResponse` while it reads `IHttpResponse.Body`. A body
interface alone does not keep the lease or connection alive.

The implementation pulls from `AResponse.Body` until Eof or enough bytes
for `T`, then decodes supported values. Byte-string types, including
`UTF8String`, are read as `AnsiString` without conversion. `TBytes` is read as
a byte array. An unmanaged fixed-size value is copied from `SizeOf(T)` bytes.
Other managed values and dynamic-array types are not supported. A malformed
or short body raises
`EHttpProtocolError` here, not in `Send`.

Usage — both forms exist, so pick the one that fits:

```pascal
var
  Dto: TMyDto;
begin
  Response := Client.Send(Request);
  // Keep Response alive while reading its body.
  // instance form (interface-compatible, dependency-injectable):
  Dto := TResponseReader<TMyDto>.Create.Read(Response);
  // static form (no temporary object):
  TResponseReader<TMyDto>.Read(Response, Dto);
end;
```

**Syntax note (verified).** FPC 3.2.4
**cannot parse a generic method under `{$mode objfpc}`** — the probe
`probe.pas` fails with `Syntax error, ";" expected but "<" found`, and
adding `{$modeswitch genericmethods}` (`probe10.pas`) does not help. Under
`{$mode delphi}` a generic method *does* compile (`probe9.pas`: generic
`class procedure Foo<T>` called as `TUtil.Foo<Integer>`). The design
therefore uses **`{$mode delphi}`** and puts the generic on a **class**
(`TResponseReader<T>`) so it also works as a specialized class when a
method-level generic is undesirable. `IResponseReader<T>` remains the
interface form for dependency injection. Details are in [fpc-runtime](fpc-runtime.md) for the full
verified-facts table.

- `StatusCode` is the HTTP/2 `:status` pseudo-header (exactly one required
  on a response).
- Pseudo-headers are **not** exposed in the public `Headers` map; they are
  surfaced through typed properties (`StatusCode`, etc.).
- **Body consumption:** the body is a stream. `Read` blocks until enough
  DATA bytes are available or `END_STREAM` is seen. A read after EOF returns 0
  and never raises `EHttpStreamError`. Every later read also returns 0, so a
  read loop ends at the first 0.
- The response object stays valid after `Send` returns even while other
  threads use the client.

## HttpRequest

```pascal
type
  THttpMethod = (hmGet, hmHead, hmPost, hmPut, hmDelete, hmConnect,
    hmOptions, hmTrace, hmPatch);

  // declared in Http2.Common.Body; Http2.Client.IBodyWriter is an alias of it
  IBodyWriter = interface
    function NextChunk(const ABuffer: TStream): Boolean;
  end;

  THttpBody = record
  private
    FData: TBytes;
    FIsSet: Boolean;
  public
    class function FromBytes(const AData: TBytes): THttpBody; static;
    class function FromString(const AData: string): THttpBody; static;
    function IsSet: Boolean;
    function Data: TBytes;
  end;

  THttpRequest = record
  private
    FMethod: THttpMethod;
    FMethodOverride: string;   // extension verbs, uppercase token
    FUrl: string;
    FHeaders: IHttpHeaders;
    FBody: THttpBody;
    FBodyWriter: IBodyWriter;
  public
    class function Create(const AMethod: THttpMethod;
      const AUrl: string): THttpRequest; static;
    function WithMethod(const AMethod: THttpMethod): THttpRequest;
    function WithMethodToken(const AToken: string): THttpRequest;  // escape hatch
    function WithHeader(const AName, AValue: string): THttpRequest;
    function WithAcceptEncoding(const AValue: string): THttpRequest;
    function WithBody(const ABody: THttpBody): THttpRequest;
    function WithBodyWriter(const AWriter: IBodyWriter): THttpRequest;
    function WithClientIdentity(const AIdentity: IClientIdentity): THttpRequest;
    function Clone: THttpRequest;
    function Url: string;
    function Method: THttpMethod;
    function Headers: IHttpHeaders;
    function Body: THttpBody;
    function BodyWriter: IBodyWriter;
  end;
```

- `WithMethodToken` is the escape hatch for extension verbs. The token is
  validated and **uppercased** before it reaches HPACK; a lowercase method
  on the wire is a protocol error.
- `WithClientIdentity` attaches the origin identity for mutual TLS to this
  request; as described in [mtls](mtls.md) "Per-request identity".
- `FBody` and `FBodyWriter` are mutually exclusive: `FBodyWriter` wins and
  `FBody.IsSet=False` is required; setting both raises.
- `FHeaders` is an interface, so copying a `THttpRequest` shares the header
  map. That is deliberate, but it makes `WithHeader` on a copy mutate the
  original as well — so any code that adds a header to a request it did not
  The build process calls `Clone` first. `Clone` copies the record and deep
  copies the header map (every repeated value preserved). `TSseReconnectLoop`
  clones its request before echoing `last-event-id`, so the caller's request
  is never modified ([server-sent-events](server-sent-events.md)).
- Pseudo-header mapping happens at encode time (`THttpRequest.ToStreamRequest`):
  `:method` ← method token, `:scheme` ← the URL scheme (`'http'` or
  `'https'`), `:path` ← path+query (`'/'` when empty), `:authority` ←
  `host[:port]` (port omitted when the scheme default). Regular headers
  follow, all names lowercased. The scheme also drives transport selection
  (TLS vs cleartext, and the cleartext policy) — as described in [fallback](fallback.md).
- `AddPseudo` is how the codec carries the pseudo-headers without them
  entering the public `Headers` map; `GetPseudo` reads one back. A caller
  cannot inject a pseudo-header into `Headers` by accident.
- A `FBodyWriter` body is single-use / non-replayable (see
  [errors-redirects](errors-redirects.md)).

## Headers and header names

`IHttpHeaders` is a map of `string` → list of `string`:

```pascal
// common/src/Http2.Common.Headers.pas
type
  IHttpHeaders = interface
    procedure Add(const AName, AValue: string);
    procedure SetValue(const AName, AValue: string);
    function GetValues(const AName: string): TArray<string>;
    function GetFirst(const AName: string): string;
    function Contains(const AName: string): Boolean;
    procedure Remove(const AName: string);
    function Names: TArray<string>;
    /// carry a pseudo-header (name starts with ':') without entering the map
    procedure AddPseudo(const AName, AValue: string);
    /// read a pseudo-header set via AddPseudo, or '' when absent
    function GetPseudo(const AName: string): string;
  end;
```

Implementation (`THttpHeaders`) uses `TDictionary<string, TStringList>` for
regular headers plus a separate `TDictionary<string, string>` for
pseudo-headers, inside a `TInterfacedObject`. Header names are normalized to
lowercase on `Add`/`SetValue`; values are preserved verbatim. Adding a
connection-specific header is rejected: `ForbiddenHeaders` is
`connection`, `keep-alive`, `transfer-encoding`, `upgrade`,
`proxy-connection`. The one RFC-defined exception is `te`, which HTTP/2
permits (RFC 9113 section 8.2.2); a **response** may carry it only with the
value `trailers`, and any other value raises `EHttpStreamError` with
`ecProtocolError` while the response headers are decoded
(`TStreamLease.HandleInboundFrame` in `client/src/Http2.Client.Stream.pas`).

The header map does not validate names or values. The caller enforces
RFC 9110 and RFC 9113 section 8.2. The unit `Http2.Common.Headers` provides
three helper functions for this check. `IsValidHeaderName` accepts a
non-empty RFC 9110 token and refuses a leading `:`. `IsValidHeaderValue`
refuses a value that holds CR, LF or NUL. `IsValidTargetPart` refuses a
target that holds a byte at or below 0x20 or the byte 0x7F. The map keeps
its current behavior.

The client request builders call the helpers. `THttpRequest.WithHeader` checks
each name with `IsValidHeaderName` and each value with `IsValidHeaderValue`.
The HTTP/1.1 request builder checks the path and the `Host` value with
`IsValidTargetPart`. The CONNECT builder checks the host of the tunnel
authority with `IsValidTargetPart`. The h2c upgrade builder checks the path and
the `Host` value with `IsValidTargetPart`. The client connection checks the
decoded value of each header field in every received HEADERS and CONTINUATION
block for CR, LF and NUL. The server request validation checks `:method` as a
token, and it checks `:path` and `:authority` with `IsValidTargetPart`.

Header names are a set of constants of common HTTP header names:

```pascal
const
  // Pseudo-headers (never mixed into the regular map).
  HeaderMethod    = ':method';
  HeaderPath      = ':path';
  HeaderScheme    = ':scheme';
  HeaderAuthority = ':authority';
  HeaderStatus    = ':status';

  // Regular headers, lowercase (HTTP/2 wire form).
  HeaderContentType   = 'content-type';
  HeaderContentLength = 'content-length';
  HeaderContentEncoding = 'content-encoding';
  HeaderAccept        = 'accept';
  HeaderAcceptEncoding = 'accept-encoding';
  HeaderUserAgent     = 'user-agent';
  HeaderAuthorization = 'authorization';
  HeaderCookie        = 'cookie';
  HeaderSetCookie     = 'set-cookie';
  HeaderCacheControl  = 'cache-control';
  HeaderLocation      = 'location';
  HeaderHost          = 'host';
  HeaderTe            = 'te';
```

HTTP/2 forbids connection-specific headers such as `connection`, `keep-alive`,
`transfer-encoding`, and `upgrade`.

```mermaid
flowchart TB
  R["THttpRequest"] --> E["HPACK encode"]
  E --> PH[":method · :scheme · :path · :authority"]
  E --> RH["regular headers, lowercased"]
  PH --> W["HEADERS + DATA on the wire"]
  RH --> W
  W --> D["decode response"]
  D --> ST[":status → StatusCode"]
  D --> HH["regular headers → Headers map"]
  D --> BS["DATA frames → Body stream"]
  BS --> RD["TResponseReader&lt;T&gt; · ReadText · JSON/XML readers"]
```

## Request and response streaming

- **Request:** a `THttpBody` is sent in one or more `ftData` frames. An
  `IBodyWriter` is pulled on the thread of the client call that sends the
  request. The library passes one `TChunkBuffer` and pulls the chunks until
  `NextChunk` returns `False`. The interface is declared in `Http2.Common.Body`,
  and the client name is an alias of it (see [body](../common/body.md)).
  - The client pulls the next chunk before it sends the chunk in hand. That
    look-ahead chunk tells the client which DATA frame is the last one.
  - `END_STREAM` is set on the DATA frame of the last chunk. A writer that
    returns its final octets with `False` sends those octets with `END_STREAM`.
    When the body has no octets, `END_STREAM` is set on an empty DATA frame,
    or on `HEADERS` when there is no body.
  - A writer body is sent with chunked transfer coding on HTTP/1.1 (RFC 9112
    section 7.1). Each chunk of the writer goes out as one HTTP chunk, and the
    body is never held whole in memory.
  - A writer body is single-use and non-replayable.
- **Response:** `Send` returns after HEADERS. The caller reads `Body` until
  `Eof`. `END_STREAM` (or a bodyless `HEADERS`) ends the body;
  `ftRstStream` mid-body surfaces from `Read`, not from the already-returned
  `Send`.
- `HEAD` responses and `204`/`304` have no body by definition; `Body.Eof` is
  immediately `True`.
- Buffered vs. streamed is an explicit choice of reader: a buffering
  `IResponseReader<T>` reads to EOF then decodes; an incremental one decodes
  per chunk.

### Request body from a producer

A request body can also come from a producer: code that writes to a `TStream`.
The factory `BodyWriterFromStream` in `Http2.Common.Body.Producers` turns a method
of the application into an `IBodyWriter`. The client finds that the writer is a
producer (`IBodyProducer`) and gives each chunk of the output to the sending place.
The body streams. The client holds at most one chunk back, and the body is never
held whole in memory.

```pascal
type
  TXmlUploader = class
  private
    FDoc: TXMLDocument;
  public
    procedure Write(const AOut: TStream);
  end;

procedure TXmlUploader.Write(const AOut: TStream);
begin
  WriteXML(FDoc, AOut);
end;

Uploader := TXmlUploader.Create;
try
  Uploader.FDoc := Document;
  Response := Client.Send(THttpRequest.Create(hmPost, 'https://api.example/upload')
    .WithHeader('content-type', 'application/xml')
    .WithBodyWriter(BodyWriterFromStream(Uploader.Write)));
finally
  Uploader.Free;
end;
```

- The thread of the call runs the producer. `Send` returns when the response starts.
  The producer runs inside `Send`, before the response is read. No thread is created.
- The producer method has the type `TStreamProducer = procedure(const AOut: TStream)
  of object`. The caller owns the object of the method, and the object lives until
  `Send` returns.
- The octets of the producer go out in chunks of `AChunkBytes` octets (default
  `cReadChunkBytes`, 16384). A `Write` blocks while the place does not take the chunk.
  On HTTP/2 the chunk waits for flow-control credit. On HTTP/1.1 the chunk waits for
  the socket.
- An empty producer sends an empty body. On HTTP/2 the body is one empty DATA frame
  with `END_STREAM`. On HTTP/1.1 the body is the last-chunk marker and the empty trailer.
- A producer that raises passes its exception to the caller of `Send`, unchanged. The
  stream is reset with `CANCEL` on HTTP/2. The connection is not reused on HTTP/1.1.
  See [errors-redirects](errors-redirects.md).
- A producer body is an `IBodyWriter`. It has the same rules: it is single-use, it is not
  retried when the peer refuses the stream, and a 307 or 308 redirect raises
  `EHttpNotReplayable` for it.
- The factory `BodyWriterFromTextWriter` gives the same body from a method that writes to
  a `TStreamWriter`. The encoding of the writer gives the octets.
- A place that pulls the writer with `NextChunk` gets the whole body in memory at the
  first call. `BuildHttp1Request` pulls the writer that way, so it holds the whole body.

## Content coding

`client/src/Http2.Client.Encoding.pas` holds the content codings the client understands:
gzip (RFC 1952) and deflate (RFC 1950, or a bare deflate stream). The codecs
rely on the zlib bindings that Free Pascal ships with the compiler
(`paszlib`/`zstream`), so the unit adds no dependency.

The client offers no coding by default. A caller opts in with
`THttpRequest.WithAcceptEncoding('gzip, deflate')`, which sets the
`accept-encoding` header. When the response names a coding the client
understands, the body is decoded transparently: the response is wrapped so
that `Body` yields plain bytes, and the `content-encoding` header (with a
`content-length` that would not match the decoded bytes) is removed. Every reader therefore
sees plain bytes, whether it is `ReadText`, `ReadAllBodyBytes`, or a typed
reader.

An SSE response is the exception to transparent decoding. For the exact
media type `text/event-stream`, the wrapper leaves the wire body,
`content-encoding`, and `content-length` unchanged. The comparison ignores
letter case and media-type parameters. `TSseSource` can thus reject a
nonidentity coding before any body read. A valid gzip body and a malformed
gzip body are both rejected as coded SSE. Other media types keep the
transparent decoding behavior described above.

`ReadText` only copies bytes verbatim; the decode happens below it, in the
body stream, so it needs no special case.

Two problems in the field shape the code:

- A server may send a bare deflate stream under the name `deflate`. The
decoder detects the container from the first two bytes (RFC 1950 section
2.2) and falls back to a bare stream when the header is absent.
- A response body is not seekable, so the gzip decoder cannot seek to the
footer to check the CRC. FPC's `TGZipDecompressionStream` skips that check
when the seek fails, which is what the body adapter arranges.

## Response size limits

`TClientSecurityOptions` (`client/src/Http2.Client.Config.Security.pas`) holds
three limits on a response body:

- `MaxResponseBytes` limits the body bytes that the connection delivers, before
  any decoding. The default is 0, which means no limit.
- `MaxDecodedResponseBytes` limits the bytes that the decoder returns. The default
  is 0, which means no limit. The limit applies to an HTTP/2 body that is coded.
- `MaxDecodeRatio` caps the decoded bytes per wire byte of a coded HTTP/2 body. The
  default is 1000 to 1. The cap is checked only after the first 1 MiB of decoded
  output, so a small body that compresses well is not refused. The value 0 turns
  the cap off.

A request overrides the wire limit with `THttpRequest.WithMaxResponseBytes`. A value
of 0 means no limit, even when the client option sets one.

When a limit is passed, the next read raises `EHttpResponseTooLarge`, a descendant
of `EHttpError`. The HTTP/1.1 pooled connection and the HTTP/2 pooled connection wrap
the raw body in `TLimitedBodyStream` (`client/src/Http2.Client.Body.Limits.pas`)
before the decoder runs, so the wire limit counts the bytes the peer sent.
`ReadAllBodyBytes` keeps its total in an `Int64` and grows its buffer by doubling.
A body that would not fit in one `TBytes` raises `EHttpResponseTooLarge`.

`ReadAllBodyBytes(ABody)` has no cap. It reads the body to EOF, and the only
limit is the size of one `TBytes`. The overload `ReadAllBodyBytes(ABody, AMaxBytes)`
takes a cap. It raises `EHttpResponseTooLarge` as soon as the total would pass
`AMaxBytes`, before the buffer grows past it, so the buffer never holds more
than `AMaxBytes` bytes. An `AMaxBytes` of 0 or less means no cap. `ReadText` and
`TResponseReader<T>.Read` have the same overload with a cap. A caller that reads
a body from a peer that it does not trust passes a cap.

A coded body is decoded only when the request sent `accept-encoding`. A response
with an unsolicited `content-encoding` passes unchanged, with its header and its
wire body. This behavior differs from the earlier client, which decoded any coded
body.

## Text, JSON, and XML helpers

Three convenience layers sit on top of the streaming API. They exist so the
common "send a small body / read the whole body" case does not need a
hand-rolled loop.

**Base library (`Http2.Client`).**

- `WithTextBody(ARequest, AText): THttpRequest` copies `AText` into the
  request body **byte for byte** and sets `content-type: text/plain` when no
  content-type is already present. It never overwrites an explicit
  content-type.
- `ReadText(AResponse): string` drains the response body to EOF and copies
  the bytes **verbatim** — no charset sniffing, no transcoding. It is the
  string counterpart of reading the raw `TBytes`. `ReadText(AResponse, AMaxBytes)`
  adds a cap on the body bytes, as described in the response size limits.
  The helper is a wrapper over `ReadText` of `Http2.Common.Body.Text`. The
  wrapper turns an `EBodyTooLarge` of the common unit into `EHttpResponseTooLarge`.
- `TResponseReader<T>` keeps its raw-passthrough semantics for byte strings,
  `TBytes`, and unmanaged fixed-size values. It does not support other managed
  types or dynamic arrays. A reader that wants interpretation must do it
  itself.

**Optional readers (`Http2.Client.Readers`).**

This unit is *outside* the core. It is the only unit with an
`fcl-json`/`fcl-xml` dependency, so it is linked only when a caller names it
in their `uses` clause.

| Helper | Returns | Notes |
|---|---|---|
| `TJsonObjectReader` / `ReadJsonObject` | `TJSONObject` | rejects a non-object body |
| `TJsonReader<T: TJSONData>` / `ReadJsonData` | `T` | any `TJSONData` descendant |
| `TXmlDocumentReader` / `ReadXmlDocument` | `TXMLDocument` | accepts `us-ascii` declarations |

- The Read helpers are wrappers over the common units of
  `Http2.Common.Body.Json` and `Http2.Common.Body.Xml`. `ReadXmlDocument` parses
  the body as its octets arrive. `ReadJsonObject` and `ReadJsonData` read the
  body to EOF before they parse it, because `fcl-json` needs the whole text.
  Each Read helper accepts at most 20 MiB (20,971,520 octets) at its input.
  This count includes syntax and whitespace and follows any body decoding.
  A longer body raises `EHttpResponseTooLarge` when the reader reaches an
  excess octet. The XML reader can report an earlier format error. A string passed to `Parse`
  is already in memory and has no body size limit. Both XML paths reject
  document type declarations. FPC 3.2.4 has no native JSON nesting limit.
  Deep JSON can exhaust the process stack even within the byte limit.
  See [formats](../common/formats.md).
- The returned object is **caller-owned**; the helper never caches or frees
  it.
- A body that does not parse raises `EHttpProtocolError`
  (`ecProtocolError`). The common units raise `EBodyFormatError`, and the
  wrapper turns it into `EHttpProtocolError` with the text `response body is ...`.
  No `fcl-json` or `fcl-xml` exception leaves the helper.
- The class forms expose a `Parse(const AText: string)` static function and a
  `Read(const AResponse)` instance method, so the same reader works on a
  string payload in a test or on a live response.
- `TXmlDocumentReader` rewrites an `encoding="us-ascii"` (or `"ascii"`)
  declaration to `utf-8` before parsing. `fcl-xml` rejects `us-ascii`, and
  US-ASCII is a strict subset of UTF-8, so the rewrite is byte-safe. No other
  declared encoding is touched, so `iso-8859-1` high bytes survive unchanged.

**Send helpers (`Http2.Client.Readers`).** These are pure request builders and never
touch the network:

- `WithJsonBody(ARequest, AData: TJSONData)` serializes `AData` (via
  `AsJSON`) and defaults `content-type: application/json`.
- `WithJsonText(ARequest, AJson)` attaches the string verbatim and applies
  the same content-type default.
- `WithXmlBody(ARequest, ADoc: TXMLDocument)` serializes the document and
  defaults `content-type: application/xml`.

Each respects an explicitly set content-type.

`WithJsonBody` and `WithXmlBody` keep the serialized text as one body
(`WithTextBody`). The body has a known length, so HTTP/1.1 sends a
`content-length`, and a redirect with status 307 or 308 can replay it. A writer
body (`WithBodyWriter`, with `XmlBodyWriter` or `JsonBodyWriter` from the common
units) has no known length, so HTTP/1.1 sends it with chunked coding, and it is
not replayable. A caller that wants the document as a writer uses the
common factories with `WithBodyWriter` directly.

## Cookies

The client sends cookies with `WithCookies(ARequest, ACookies: TParameters)` from
`Http2.Client.Cookies`. The map holds the pairs of the `cookie` field, and
`WithCookies` writes them as one field value, for example `a=1; a=3; b=2`. An empty
map adds no field. A second call adds a second `cookie` field, which HTTP/2 allows.

```pascal
var
  LCookies: TParameters;
  LRequest: THttpRequest;
begin
  LCookies := TParameters.Create;
  LCookies.Add('session', 'abc').Add('theme', 'dark');
  LRequest := WithCookies(THttpRequest.Create(hmGet, 'https://example.test/home'), LCookies);
end;
```

The client reads the cookies that a response sets with `GetSetCookies`, from
`Http2.Common.Cookie`. The function parses each `set-cookie` field into a
`THttpCookie`, in field order, and it raises `EBodyFormatError` when a field does not
parse. A `THttpCookie` gives its name, its value and its attributes as properties.

```pascal
var
  LCookies: TArray<THttpCookie>;
  LCookie: THttpCookie;
begin
  LCookies := GetSetCookies(LResponse.Headers);
  for LCookie in LCookies do
    if LCookie.Name = 'session' then
      LSession := LCookie.Value;
end;
```

The record `TParameters` and the cookie types are described in
[Cookies](../common/cookies.md). The cookie names are case-sensitive, and the
values of one name keep their order.

## RFC references

- [RFC 6265](https://www.rfc-editor.org/rfc/rfc6265.html), checked 2026-11-18. The
  cookie grammar and the user agent rules that the cookie helpers follow.
- [RFC 9110](https://www.rfc-editor.org/rfc/rfc9110.html), checked 2026-11-18 against
  `doc/references/rfc9110.txt`. The HTTP-date formats (section 5.6.7).
- [RFC 1950](https://www.rfc-editor.org/rfc/rfc1950.html), checked 2026-11-11.
- [RFC 1952](https://www.rfc-editor.org/rfc/rfc1952.html), checked 2026-11-11.
- [RFC 9113](https://www.rfc-editor.org/rfc/rfc9113.html), checked 2026-11-11.
