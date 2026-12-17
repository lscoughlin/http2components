# Changelog

## 0.37.0 — in development

- Development follows the 0.36.0 source release.

## 0.36.0 — 2026-12-17 (source release)

- The common and client JSON and XML body readers accept up to 20 MiB
  (20,971,520 input octets). A read beyond this limit raises `EBodyTooLarge`
  in the common readers and `EHttpResponseTooLarge` in the client readers.
- The XML parsers reject document type declarations. The streaming reader
  still accepts supported XML encoding declarations across body chunks.
- A JSON value of the wrong type now gives `ecProtocolError` in the generic
  client reader. The FPC 3.2.4 JSON parser has no native nesting limit.
  Deeply nested input can exhaust the process stack within the byte limit.

## 0.35.0 — 2026-12-02 (source release)

- This release is a source release. It has no binary artifacts.
- This release fixes two defects of 0.34.1 in the server. It has no change of the API.

### Server

- Fix: an application that compiles the library with range checks (`-Cr`) lost HTTP/2
  connections. A read that left no octet in the input buffer moved from an index one past
  the buffer. The range error closed the connection, often before the response. The defect
  is in 0.34.1.
- Fix: the head time limit and the body time limits of an HTTP/1.1 request used two clocks.
  The core stamped the request with the SysUtils tick, and the idle check of the async server
  compared it with the mORMot2 tick. On macOS the two ticks have different bases. With a
  5 s head limit and an incomplete request head, a build without overflow checks sent the
  408 after 0.5 s, and a build with overflow checks (`-Co`) sent no answer in 40 s. The idle
  check now takes the SysUtils tick. The defect is in 0.34.1.

### Tests

- The common and server test runs compile with range and overflow checks.

## 0.34.1 — 2026-11-21 (source release)

- This release is a source release. It has no binary artifacts.
- This release fixes two defects of 0.34.0, one in the client and one in the server. It has
  no change of the API.
- Documentation: the pages of the server I/O pool and of the client mutual TLS describe the
  abortive close and the report of a rejected client certificate. The WebSocket client has
  HTTP/1.1 tests of the failed-write rule. The verification records list only the items that
  remain open.

### Client

- Fix: a TLS client-certificate alert could be lost on an HTTP/2 connection when the write
  of the connection failed first. The client read the peer alert for at most 100 ms after
  the failed write, and it ended that read at the first timeout or interrupt. The stream
  then reported `EHttpConnectionError` and not `EHttpTlsClientAuthError`. The client now
  reads the peer alert until 300 ms after the failed write, and it reads again after a
  timeout or an interrupt. A deterministic test of the TLS socket delivers the alert
  150 ms after the failed write, and again after an interrupt that a queued frame sends
  before the failed write. Before the fix, both runs raised `EHttpConnectionClosed`
  with the write error. After the fix, both raise `EHttpTlsClientAuthError` with
  "certificate required". A silent peer delays a failed write by at most 300 ms, 200 ms
  more than before. The defect is in 0.34.0.

### Server

- Fix: a close that aborted a connection could raise an exception and leave the connection
  in the server. The close set the socket option `SO_LINGER` to zero with no guard. When the
  peer had already reset the socket, the system call failed with `EINVAL` on macOS, and the
  exception left the call that started the close: `Stop`, or a write that failed. The
  connection was not removed. The close now ignores the failed option and removes the
  connection. Evidence: in 30 runs of `TDetachLiveTest` on macOS arm64 before the fix, 3 runs
  failed with `ENetSock` ("SetOptions(65535,128)", `EINVAL`) in a test that calls `Stop` after
  the client closes. The defect is in 0.34.0.

## 0.34.0 — 2026-11-20 (source release)

- This release is a source release. It has no binary artifacts.
- Documentation: the verification records state the results of the full Linux run of
  2026-11-20 in [current-status](doc/verification/current-status.md). The earlier
  verification records and the source records of the client and the server are removed from
  `doc/verification`. The file `harness-expectations.tsv` of the client harness gate is in
  `tools/client/validate`.

### Client

- **New.** WebSocket over HTTP/2 (RFC 8441). A WebSocket runs on a stream of a pooled HTTP/2
  connection to its origin, with the extended `CONNECT`. The request setting
  `WithProtocolMode` takes `wpmAuto` (the default), `wpmHttp1` or `wpmHttp2`. `wpmHttp2`
  dials HTTP/2 for the WebSocket and raises `EHttpWebSocketError` when the peer does not
  advertise the extended `CONNECT` or selects no HTTP/2. A `ws` URL uses HTTP/2 only with
  `WithClearText(ctPriorKnowledge)`.
- **Behavior change.** Under the default `wpmAuto`, a WebSocket uses a live pooled HTTP/2
  connection to its origin when one exists and advertises the extended `CONNECT`. A normal
  `https` request that ran over HTTP/2 leaves such a connection in the pool. Without one, the
  WebSocket runs as in 0.33.0: its own HTTP/1.1 dial, with the ALPN offer `http/1.1` alone, and
  no extra TLS connection.
- Fix: a sender that waited for flow-control credit could miss the wake-up sent when the
  peer ended or reset its stream. The reader thread set the peer flag outside the
  connection lock. A sender that tested the flag and then registered its wait did not
  see a wake that came between the two steps, so it waited for its full time limit. The
  sender now tests the flag again after it registers. In a test of 200 races, 72 senders
  on a peer end and 63 senders on a peer reset waited for the time limit before the fix.
  The defect is in 0.33.0.
- Fix: a request that started while the server rejected the client certificate after the
  TLS handshake could fail with `EHttpProtocolError` ("HEADERS already sent or stream
  closed") instead of `EHttpTlsClientAuthError`. The connection failed between the start
  check and the first frame of the stream, so the stream reported its own state error
  and not the connection failure with the TLS alert. The stream now reports the connection
  failure. In 20 runs of the `TMutualTlsRejectTest` suite, 16 runs failed before the fix.
  The defect is in 0.33.0.
- Fix: a write on a TLS connection that the peer had already failed could raise
  `EHttpConnectionError` ("TLS session is not writable") instead of `EHttpTlsClientAuthError`.
  A pending-input check read the peer's client-certificate alert and dropped its error. The
  session stayed failed, and the next write raised a generic error without the alert. The write
  now raises the failure that the session stored, with its alert. The defect is in 0.33.0.
- Fix: a WebSocket whose write failed could end with no `OnClose` and no `OnError`. A failed
  write set the abort flag, which is also the flag of a caller `Abort`, and that flag drops
  the pending messages and the callbacks. A `Close` frame of the peer that was already on
  the wire was lost, and a session that ended with no `Close` frame gave no terminal
  callback. A failed write now only ends the output. The reader still reads, so a `Close`
  frame gives `OnClose` with the code of the peer, and a session that ends with no `Close`
  frame gives one `OnError` after the close timeout. An `Abort` of the caller still drops
  the callbacks. The defect is in 0.33.0 for HTTP/1.1, which shares this code. No test of
  the HTTP/1.1 case exists yet.

### Server

- Fix: a server closed a connection with `ENHANCE_YOUR_CALM` after about 100 streams that
  ended with an empty `DATA` frame carrying `END_STREAM`, when they came in a short time. The
  server counted each such frame against the empty `DATA` bucket (100 tokens, refilled 10 a
  second), so a client that sent a body with no octets for each of many requests lost its
  connection and every stream on it.
  The bucket now counts only the empty frames that do not end their stream. In the
  multiplexing test of 200 sockets over one connection, the connection closed after 124
  sockets before the fix. The defect is in 0.33.0.
- Fix: a WebSocket session over HTTP/2 closed with 1008 ("too many messages wait for the
  application") when a client sent a burst of small messages and the handler was slower
  than the burst. The default queue holds 16 messages, so the server closed the session
  at the 17th message, although the client kept to the stream window. In the test with a
  blocked handler and 100 messages of about 10 octets each, the close with 1008 came before
  the release. After the fix, the same test receives all 100 messages in order, and no
  close. The defect is in 0.33.0.
- **Behavior change.** On HTTP/2, `QueuedMessages` no longer closes a WebSocket session.
  A message past the count is admitted, and the credit of the arriving octets waits until the
  handler takes messages, so the stream window holds the peer. The server-wide byte budget
  `MaxWsQueuedBytes` bounds the queue. A message in memory now charges its payload plus 256
  octets to the budget, on every channel, so the budget of small messages is smaller than
  before. On an HTTP/1.1 upgrade and a unix socket, a message past `QueuedMessages` still
  closes the session with 1008.
- Fix: a handler that raised an exception before its response head left the HTTP/2 stream
  open while the peer still sent its request body. The stream kept its buffered octets, and
  the peer stalled at the stream window. In the test with 100 failing requests that each sent
  a 4 KiB body, 100 streams stayed open after the last 500, and in the test with a 1 MiB
  body the body stopped at the 64 KiB window with no reset. The server now resets the
  stream with `NO_ERROR` after the 500 when the body is not complete, and it empties the
  buffer and refills the connection window at once. In the same tests no stream stays
  open and the body ends. The defect is in 0.33.0.
- **Behavior change.** On HTTP/1.1, a handler exception before the response head gets a
  `500` with no body and keeps the connection open, when the request is keep-alive, not
  chunked, under 256 KiB, and without `Expect: 100-continue`. The server reads and discards
  the unread body first. Before, every such exception closed the connection after the 500.
  A larger body still closes the connection.

## 0.33.0 — 2026-11-19 (source release)

- This release is a source release. It has no binary artifacts.

### WebSocket

- **Breaking change of the API.** `IWsHandler.Message` takes an `IBodyReader` in place of
  a `TBytes`: `procedure Message(const ASession: IWsSession; const AMessage: IBodyReader;
  const AText: Boolean)`. A message can be larger than memory, and a handler reads it one
  chunk at a time. A message that ends inside `InlineLimit` (65536 octets) is complete in
  memory, and a read never waits. A longer message goes to the handler when it passes the
  limit, and a bounded pipe carries the later octets. Every handler changes. A handler
  that wants the whole message calls `ReadAllBody`.

  Old shape of a handler:

  ```pascal
  procedure TEchoHandler.Message(const ASession: IWsSession; const AData: TBytes;
    const AText: Boolean);
  begin
    ASession.Send(AData, AText);
  end;
  ```

  New shape of the same handler, with the whole message in one call:

  ```pascal
  procedure TEchoHandler.Message(const ASession: IWsSession; const AMessage: IBodyReader;
    const AText: Boolean);
  begin
    ASession.Send(ReadAllBody(AMessage), AText);
  end;
  ```

  New shape of a handler that reads one chunk at a time and keeps no whole message. The
  octets of the call that answers False are the last chunk:

  ```pascal
  procedure TCountHandler.Message(const ASession: IWsSession; const AMessage: IBodyReader;
    const AText: Boolean);
  var
    Buf: TChunkBuffer;
    More: Boolean;
    Total: Int64;
  begin
    Total := 0;
    Buf := TChunkBuffer.Create;
    try
      repeat
        Buf.Reset;
        More := AMessage.ReadChunk(Buf);
        Inc(Total, Buf.Size);
      until not More;
    finally
      Buf.Free;
    end;
  end;
  ```

- **Behavior change.** A text message is valid UTF-8 up to the last octet that the handler
  has read. A bad octet after the handler has read part of a streamed message closes the
  session with 1007, and the next read raises `EStreamCancelled`.
- **Behavior change.** A handler that reads a streamed message holds one streaming pool
  thread for the whole read. The default `StreamPoolSize` is 1, so one such handler
  stops every other WebSocket session and event stream until it returns. An application
  that reads long messages sets `StreamPoolSize` above the number of sessions that read at
  the same time. The tick, a Pong, `Closed` and the steps of `SendStream` of the same
  session wait until `Message` returns.
- A handler that returns before the end of a message does not hold the message: the
  session drops the octets that wait and the octets that still arrive, and it credits them
  to the channel.
- New options of `TWsOptions`: `WithInlineLimit` (default 65536), `WithInboundPipeBytes`
  (default 1048576) and `WithInboundStallMs` (default 30000). A read of a streamed
  message that gets no octet for `InboundStallMs` closes the session with 1008 (reason
  `the message stalled`). A streamed message that fills the pipe on a channel that has no
  flow control (an HTTP/1.1 upgrade, a Unix socket) closes the session with 1009 (reason
  `the handler reads too slowly`). On HTTP/2 the pipe has no cap: the credit of the
  octets of a pipe returns as the handler reads them, so a slow handler slows its own
  stream only. `Validate` requires `InboundPipeBytes` of at least `InlineLimit` plus
  `MaxFrameSize`.
- A streamed message counts once in `QueuedMessages` and in the message bucket, and it
  charges `MaxWsQueuedBytes` with `InboundPipeBytes` from its start until its handler
  returns. With the default 128 MiB budget about 128 streamed messages can run at once; a
  program with more raises `MaxWsQueuedBytes` or lowers `InboundPipeBytes`. A program that
  streams a message over 64 MiB raises `MaxFragments` with `MaxMessageSize`.
- The stall deadline covers a blocked `Read` only. A handler that blocks outside `Read`
  holds its pool thread, and on a channel without flow control the session closes with
  1009 when the pipe fills.
- The end of a session aborts the pipe of a message that still arrives, before the
  streaming pool stops. When a stream was cancelled on the IO thread (a peer
  `RST_STREAM`, a stream error, a connection error or a token bucket trip), a session
  that returned credit for its message pipe could wake the writer inside that cancel.
  The flush closed the stream, and the core then closed it again. Each close released the
  reference of the core, so the stream was freed while its channel still held it. A credit
  call of a stream-pool thread that had started before the reset then failed in the stream
  lock, and the thread kept the connection lock. The core now releases its reference one
  time for each stream, and a flush inside the end of all streams no longer fails the loop
  over the streams.
- **Behavior change.** `IWsSession.SendStream` sends each chunk of the writer as one
  fragment of the message, and it returns at once. A full channel parks the stream
  until the channel drains. While a stream runs, `Send` and `SendStream` return
  `srFull`. `MaxMessageSize` limits one chunk, not the whole streamed message.
- `SendStream` takes its own reference to the writer, so a writer that the caller makes in
  the call and does not keep is released when the call ends. In version 0.32.0 such a
  writer was never freed.
- `SendStream` runs a writer that supports `IBodyProducer`, for example the writer of
  `BodyWriterFromStream`, with `Produce` on one streaming pool thread. Each chunk of the
  producer is one fragment, and the last chunk has the FIN bit. A producer that writes
  nothing sends one empty text or binary frame with FIN. When the channel is full, the
  `Write` of the producer blocks until the channel drains, until a poll of 250
  milliseconds finds room, or until the session ends. The end of the session raises
  `EStreamCancelled` in the next `Write` that fills a chunk, or at the end of the
  producer, and the handler gets no `Failed` for it. A producer that raises fails the
  session once, with `Failed` and one Close frame with code 1011. A producer holds one
  streaming pool thread while it runs, so an application that streams with producers sets
  `StreamPoolSize` above the number of producers that can run at the same time. New unit:
  `Http2.Server.WebSocket.Pump.Producer`.
- New option `TWsOptions.WithOutboundStallMs` (default 30000, at least 1). When the channel
  refuses one fragment of a producer for that time, the session closes with 1008 (reason
  `the send stalled`) and the producer ends with `EStreamCancelled`. A peer that keeps its
  connection open and reads nothing therefore does not hold a streaming pool thread for ever.
- While a producer runs, the replies to a Ping go out between its fragments, so a reply
  that the IO thread deferred does not wait until the producer ends.
- The sink of a producer keeps its first failure, and skips a call with no octets that is
  not the last call. A producer that catches the failure of the sink and writes on can no
  longer complete a message with a missing fragment: the session fails.

  ```pascal
  procedure TRows.WriteRows(const AOut: TStream);
  begin
    // each Write blocks while the channel is full
    AOut.WriteBuffer(Row1[1], Length(Row1));
    AOut.WriteBuffer(Row2[1], Length(Row2));
  end;

  ASession.SendStream(BodyWriterFromStream(Rows.WriteRows), True);
  ```

### Client

- The reader helpers of `Http2.Client.Readers` (`ReadJsonObject`, `ReadJsonData`,
  `ReadXmlDocument` and the classes `TJsonObjectReader`, `TJsonReader<T>` and
  `TXmlDocumentReader`) and `ReadText` of `Http2.Client` are wrappers over the common
  units of `Http2.Common.Body`. Their names and signatures do not change. A body that
  does not parse still raises `EHttpProtocolError` with `ecProtocolError`, and the text
  of the message does not change. `ReadXmlDocument` parses the body as it arrives. The
  send helpers `WithJsonBody`, `WithJsonText` and `WithXmlBody` keep their behavior: the
  body stays one text, so the request has a known length and a 307 or 308 redirect can
  replay it. See `doc/design/common/formats.md`.
- The HTTP/1.1 client sends a request body from an `IBodyWriter` chunk by chunk, with
  chunked transfer coding. It no longer holds the whole body in memory. The other
  `IBodyWriter` paths already stream: the server response, the server WebSocket stream
  and the HTTP/2 client upload. This release adds tests for them.
- The client sends a request body from a producer. `BodyWriterFromStream` in
  `Http2.Common.Body.Producers` makes an `IBodyWriter` from a method that writes to a
  `TStream`, and `BodyWriterFromTextWriter` does the same for a `TStreamWriter`. The
  thread of the call runs the producer, on HTTP/2 and on HTTP/1.1. Each chunk goes out
  when the producer writes it. A producer that raises ends the call with its exception:
  the HTTP/2 stream is reset with `CANCEL`, and the HTTP/1.1 connection is not reused. A
  cancelled call raises `EHttpStreamError` in the producer's `Write`. A request with a
  producer body is not replayed on a 307 or 308 redirect. See
  `doc/design/client/messages.md`.

  ```pascal
  Response := Client.Send(THttpRequest.Create(hmPost, Url)
    .WithHeader('content-type', 'application/xml')
    .WithBodyWriter(BodyWriterFromStream(Uploader.Write)));
  ```
- **Behavior change.** A read of a response body after its end returns 0. It no longer
  raises `EHttpStreamError`. Every later read also returns 0. A read loop ends at the
  first 0, as before. A caller that caught `EHttpStreamError` for this case gets no
  exception now.

  Old code, a second read after the end raised:

  ```pascal
  N := Body.Read(Buf, SizeOf(Buf));   // 0: the end
  try
    Body.Read(Buf, SizeOf(Buf));      // raised EHttpStreamError
  except
    on EHttpStreamError do ;
  end;
  ```

  New code, both reads return 0:

  ```pascal
  N := Body.Read(Buf, SizeOf(Buf));   // 0: the end
  N := Body.Read(Buf, SizeOf(Buf));   // 0, no exception
  ```

- **Breaking change of the API.** `IHttpBodyStream` extends `IBodyReader` and so has
  `ReadChunk(const ABuffer: TStream): Boolean`. `Read` and `Eof` keep their shape. A unit
  that implements `IHttpBodyStream` must give `ReadChunk` too. The easy way is to derive
  its class from `TBodyReaderBase` in `Http2.Common.Body` and to mark its `Read` as
  `override`.

  Old shape of a body class:

  ```pascal
  TMyBody = class(TInterfacedObject, IHttpBodyStream)
  public
    function Read(var ABuffer; const ACount: LongInt): LongInt;
    function Eof: Boolean;
  end;
  ```

  New shape of the same class:

  ```pascal
  TMyBody = class(TBodyReaderBase, IHttpBodyStream)
  public
    function Read(var ABuffer; const ACount: LongInt): LongInt; override;
    function Eof: Boolean;
  end;
  ```

- Fix: a flow-control round trip cost one poll interval of 20 ms. The connection thread
  reads and writes in one loop, and it blocked in a read for the full interval when it
  had no input. A `WINDOW_UPDATE` or a `DATA` frame that a stream thread queued in that
  time waited for the end of the interval. A peer that waits for credit sends no octet,
  so each window of a body cost 20 ms: a download read in steps of 64 KiB, and an
  upload, were bound by the poll and not by the loopback. A queued frame now ends the
  blocked read at once. The new interface `IReadInterrupt` (unit
  `Http2.Client.Tls.Types`) gives a socket this wake channel. `TPlainSocket` uses a
  pipe, and `TTlsSocket` passes the call to its transport. A custom `IHttp2Socket`
  without the interface keeps the timed read, as before. The window rules are the same.

- Fix: a download over `h2c` took about 40 ms for each 32 KiB of body on Linux, so 4 MiB
  took 5.3 s and 64 MiB took 85 s. The client socket had Nagle on, and `WriteFrame` wrote
  the 9 octet header and the payload in two calls. The second call of each
  `WINDOW_UPDATE` waited for the delayed ACK of the server, about 40 ms, and the server
  waited for the credit. `TPlainSocket` now sets `TCP_NODELAY`, and `WriteFrame` writes
  a frame in one call. On the same host 4 MiB now takes 63 ms and 64 MiB takes 0.4 s.

- New function `WithCookies(ARequest, ACookies: TParameters)` in the unit
  `Http2.Client.Cookies`. It adds one `cookie` field with the pairs of the map. An empty
  map adds no field. The client messages document has a section on cookies.

- Fix: a second thread that read one response body through a stream lease could take
  frames that the first thread waited for, because the lease did not check its readers.
  A second read that overlaps the first one now raises `EInvalidOperation`. A read
  through `IHttpResponse.Body` already waited for the connection lock, so only direct
  callers of the lease were exposed. The defect is in 0.32.0.

### Server

- **Breaking change of the API.** `IServerRequest.ReadChunk` takes a `TStream` in place
  of an `out TBytes`: `function ReadChunk(const ABuffer: TStream): Boolean`. The request
  now extends `IBodyReader`, which declares `ReadChunk`. `ReadChunk` appends the next
  buffered chunk to the stream that the caller gives. It blocks while the buffer is
  empty and the body has not ended, as `Read` does, and it raises `EHttpTimeout` at the
  read timeout. Before, it answered True with no octet while the buffer was empty.
  A False answer writes no octet, and the end repeats on each later call.

  Old shape of a handler that reads the body in chunks:

  ```pascal
  procedure TEchoHandler.Handle(const ARequest: IServerRequest;
    const AResponse: IServerResponse);
  var
    Chunk: TBytes;
  begin
    AResponse.SendHeaders(200, nil, False);
    while ARequest.ReadChunk(Chunk) do
      AResponse.Write(Chunk);
    AResponse.Finish;
  end;
  ```

  New shape of the same handler. The loop keeps the octets of a call that returns
  False, because the last chunk can come with that answer. It sends each chunk at
  once, so the handler never holds the whole body:

  ```pascal
  procedure TEchoHandler.Handle(const ARequest: IServerRequest;
    const AResponse: IServerResponse);
  var
    Buf: TChunkBuffer;
    More: Boolean;
  begin
    AResponse.SendHeaders(200, nil, False);
    Buf := TChunkBuffer.Create;
    try
      repeat
        Buf.Reset;
        More := ARequest.ReadChunk(Buf);
        if Buf.Size > 0 then
          AResponse.Write(ChunkBytes(Buf));
      until not More;
    finally
      Buf.Free;
    end;
    AResponse.Finish;
  end;
  ```

  A handler that needs the whole body can call `Body := ReadAllBody(ARequest)`
  instead.

- **New.** A response body can be a producer. A producer writes to a `TStream`, and
  `BodyWriterFromStream` (in `Http2.Common.Body.Producers`) makes the body from it. The
  response runs the producer on the handler thread, when `Finish` runs (HTTP/2) or when
  `SetBodyWriter` runs (HTTP/1.1). Each `Write` of the producer blocks while the outbound
  buffer is full, so a producer writes a body of any size with bounded memory. An
  exception of the producer passes to the handler. A writer that is not a producer works
  as before. `TCompressingBodyWriter` over a producer is a producer too, so the coded body
  streams. An example is `examples/server/xml_stream.pas`:

  ```pascal
  procedure TXmlHandler.Handle(const ARequest: IServerRequest;
    const AResponse: IServerResponse);
  var
    Producer: TXmlDocumentProducer;
  begin
    Producer := TXmlDocumentProducer.Create(cItemCount);
    try
      AResponse.SendHeaders(200, ContentTypeHeaders('application/xml'), False);
      AResponse.SetBodyWriter(BodyWriterFromStream(Producer.Write));
      AResponse.Finish;
    finally
      Producer.Free;
    end;
  end;
  ```

- **Behavior change.** The stop of the server-side streaming pool and of the WebSocket
  watchdog is prompt. A stop no longer waits for the park interval of each worker (up to
  250 ms per thread) or for the 100 ms of a thread join. One wake-up chain wakes the
  workers, and the threads end by themselves. A test class of 200 server stops fell from
  about 75 s to about 19 s on the Mac.

- Fix: a request body larger than the stream window stalled. A handler that read a body
  of more than 65535 octets (the first window) could wait at the read timeout and end
  with `EHttpTimeout` and status 500. A handler read returned credit to the stream, but
  nothing woke the IO thread, so the `WINDOW_UPDATE` stayed in the buffer of the stream
  until some other event ran the flush. A client that waited for credit sent no event.
  A read now asks the write waker to signal the IO thread, outside the connection lock.
  The flow-control rules are the same: the credit is for octets that the handler read.

- Fix: a connection that carries WebSocket messages over HTTP/2 could stop, and the server
  could not be stopped. The defect is in 0.32.0. It showed with large messages on several
  streams of one connection, and also with one very large message. The IO thread held the
  connection lock and waited for the send lock of the connection, while the send loop held
  the send lock and waited for the connection lock. The connection then made no progress,
  and every other thread that needed the connection lock, and `Stop`, waited behind it.
  The send loop now reads the pending output and the drained state of the connection
  outside the send lock, so it never waits for the connection lock while it holds the
  send lock.

- Fix: when another connection reset a stream with the same stream id, the server removed a
  queued request of one connection. The defect is in 0.30.0, 0.31.0 and 0.32.0. It showed
  only when every handler thread was busy, so that requests waited in the queue. One queue
  serves all connections, and stream ids are per connection, so a reset of stream 1 on one
  connection removed the waiting stream 1 of another connection. That request never ran,
  and its client waited. A reset now removes only the queued request of that stream on that
  connection.

### Common

- New constants for header names and status codes. `Http2.Common.Headers` (and
  `Http2.Common`) gain 29 header names, among them `HeaderEtag`, `HeaderVary`,
  `HeaderDate`, `HeaderRange`, `HeaderOrigin`, `HeaderRetryAfter`, `HeaderUpgrade` and the
  five `HeaderSecWebSocket*` fields. The new unit `Http2.Common.Status` names the HTTP
  status codes (`HttpStatusOk`, `HttpStatusNotFound`, `HttpStatusServiceUnavailable` and
  the others of RFC 9110 section 15, with 428, 429, 431, 451 and 511). The additions are
  not breaking; no existing name changes.
- New format helpers over `IBodyReader` and `IBodyWriter`, in four units. The units
  `Http2.Common.Body.Text` (`ReadText`, `TextBodyWriter`), `Http2.Common.Body.Json`
  (`ParseJson`, `ReadJson`, `ReadJsonObject`, `JsonBodyWriter`) and
  `Http2.Common.Body.Xml` (`ParseXml`, `ReadXml`, `XmlBodyWriter`) read and write a
  body. The unit `Http2.Common.Body.Streams` holds `TReaderStream`, a read-only stream
  over a reader with a pushback, and the base class `TSerializedBodyWriter`. A format
  error raises `EBodyFormatError`, declared in `Http2.Common.Body`. The JSON and XML
  units are separate, so a program that does not use them does not link fcl-json or
  fcl-xml. The XML reader parses the body as its octets arrive. The JSON reader reads
  the whole body first, because fcl-json needs the whole text. See
  `doc/design/common/formats.md`.
- The server example `examples/server/json_echo.pas` reads a JSON request with
  `ReadJson` and answers with `JsonBodyWriter`. The server library is unchanged.
- A program that uses both `Http2.Client` and `Http2.Common.Body.Text` gets an
  ambiguous `ReadText`. The program qualifies the name of one of them.
- **Breaking change of the API.** `IBodyWriter.NextChunk` takes a `TStream` in place of
  an `out TBytes`: `function NextChunk(const ABuffer: TStream): Boolean`. The library
  passes one reusable `TChunkBuffer`, so a long body makes no allocation for each
  chunk. The client and the server share this one interface, declared in
  `Http2.Common.Body`. The names `Http2.Client.IBodyWriter` and
  `Http2.Server.IBodyWriter` stay as aliases of it. A writer that has a `TBytes`
  appends it with `ChunkAppend`. A call that returns False and writes octets sends
  those octets as the last chunk, and then the body ends.

  Old shape of a small writer:

  ```pascal
  function TGreeting.NextChunk(out ABuffer: TBytes): Boolean;
  begin
    Result := not FSent;
    if Result then
      ABuffer := BytesOf('hello');
    FSent := True;
  end;
  ```

  New shape of the same writer:

  ```pascal
  function TGreeting.NextChunk(const ABuffer: TStream): Boolean;
  begin
    Result := not FSent;
    if Result then
      ChunkAppend(ABuffer, BytesOf('hello'));
    FSent := True;
  end;
  ```

- New interface `IBodyReader` in `Http2.Common.Body`, the inbound partner of
  `IBodyWriter`. `ReadChunk(const ABuffer: TStream): Boolean` appends the next chunk to
  the buffer. `Read` gives the octets of the body. The end of a body repeats on each
  later call. The base class `TBodyReaderBase` gives `ReadChunk` for a class that has
  `Read`. The helpers `ReadAllBody` and `CopyBody` read a body to its end. The new
  exceptions `EBodyTooLarge` and `EBodyFormatError` derive from `Exception`. The change
  adds to the API only. No existing routine changes.
- **Change of the interface `IBodyReader`.** `IBodyReader` gains two methods:
  `GetStream: TStream` gives a read-only, non-seekable stream over the body, and
  `GetStreamReader: TStreamReader` (the class of the FCL unit `streamex`) gives a text
  reader over that stream. The caller owns both results and frees them. The stream is
  for one pass, and it holds a reference to the reader. The class `TBodyReaderBase`
  gives both methods, so a class that derives from it needs no change. A class that
  implements `IBodyReader` without `TBodyReaderBase` adds the two methods, each as a
  one-line delegate:

  ```pascal
  function TMyReader.GetStream: TStream;
  begin
    Result := BodyStream(Self);
  end;

  function TMyReader.GetStreamReader: TStreamReader;
  begin
    Result := BodyStreamReader(Self);
  end;
  ```

  A class that lists a descendant interface, such as `IServerRequest`, casts itself to
  that interface: `BodyStream(Self as IServerRequest)`. The class `TReaderStream` moved
  to `Http2.Common.Body`. The unit `Http2.Common.Body.Streams` keeps the name as an
  alias. The common library now uses the unit `streamex`, which the FCL package holds.

- New cookie types and helpers in `Http2.Common.Cookie`: the advanced record
  `THttpCookie` (`Parse`, `TryParse`, `ToString`, and the `With` methods that give a
  changed copy), `GetCookies`, `GetSetCookies`, `ParseCookies`, `CookieHeaderValue`,
  and `AddSetCookie`. `FormatHttpDate` and `TryParseHttpDate` give the HTTP-date
  formats of RFC 9110 section 5.6.7. See the document `doc/design/common/cookies.md`.
- New record `TParameters` in `Http2.Common.Parameters`: a case-sensitive map of a
  name to its values, in insertion order. A copy of the record shares the map, and
  `Copy` gives an independent map. The cookie helpers use it. The document describes the
  sharing rule.
- The rules of `THttpCookie.Parse`: an attribute with an unknown name or a malformed value
  is ignored, as RFC 6265 section 5.2 says. A name that is not a token, or a value with
  a forbidden octet, raises `EBodyFormatError`.
- New producers: code that writes to a `TStream` or a `TStreamWriter` becomes the body of
  an `IBodyWriter`. It streams, and it needs no thread of its own. The interfaces
  `IBodyChunkSink` (the place that gets the chunks; a `Chunk` call blocks for backpressure)
  and `IBodyProducer` (`Produce` runs the producer on the calling thread) are declared in
  `Http2.Common.Body`. The new unit `Http2.Common.Body.Producers` holds the factories
  `BodyWriterFromStream` and `BodyWriterFromTextWriter`, the producer stream
  `TProducerStream`, and a buffered fallback for a caller that pulls the writer with
  `NextChunk`. The stream keeps one chunk back, so the last chunk has `ALast` True. The
  change adds to the API only. See `doc/design/common/body.md`, section "Producers".

  Example of a stream producer:

  ```pascal
  procedure TReport.WriteBody(const AOut: TStream);
  begin
    WriteXML(FDocument, AOut);
  end;

  Writer := BodyWriterFromStream(Report.WriteBody);
  ```

  Example of a text producer. A nil encoding gives UTF-8 without a byte order mark:

  ```pascal
  procedure TGreeting.WriteBody(const AOut: TStreamWriter);
  begin
    AOut.WriteLine('hello');
    AOut.Write('world');
  end;

  Writer := BodyWriterFromTextWriter(Greeting.WriteBody);
  ```

## 0.32.0 — 2026-11-16 (source release)

- This release is a source release. It has no binary artifacts.
- Every program in `examples/`, `tools/client/` and `test/` has a Lazarus
  project file (`.lpi`) that `lazbuild` builds.
- The package `http2tlslib` builds with a plain `lazbuild` run. It requires the
  upstream package `TlsLib4PascalPackage`.
- The client, server, OpenSSL, readers and TlsLib packages no longer put
  `common/src` on their unit paths. They use the units of the `http2common`
  package.
- The generated package units are ignored by git: `http2common.pas`,
  `http2client.pas`, `http2clientreaders.pas`, `http2server.pas`,
  `http2openssl.pas` and `http2tlslib.pas`. `task build` compiles the facade
  units `Http2.OpenSSL.pas` and `Http2.TlsLib.pas` instead.

## 0.31.0 — 2026-11-14 (source release)

This release is a source release. It has no binary artifacts. This work fixes
security findings from the security review. The fixes are listed by area. The
behavior changes that a caller can notice follow the list.

### Security fixes

Common:

- `TURI` and `ParseURI` follow RFC 3986. They refuse a backslash, a space, a
  control byte, a non-ASCII byte, a zone identifier and a fragment with a number
  sign.
- Header names, header values and request targets pass one byte check.
- The HPACK integer decoder bounds its continuation octets.
- The HTTP/2 wire error codes, raw codes, window increments and PUSH_PROMISE role
  are checked.

Client:

- The redirect policy decides which hosts a redirect can reach. Credential headers
  are removed when a redirect changes the origin. A relative `Location` is resolved
  against the request URI.
- The stream receive queue is bounded. Frames on an idle stream are refused.
- Response sizes and the ratio of decoded bytes to encoded bytes are capped.
- The response header block is bounded, and decoded header values are checked.
- Control bytes are refused at the request call sites.
- The HTTP/1.1 parser is strict. An HTTP/1.1 connection with unread input is retired.
- Server-sent event lines and events are capped. The retry delay is capped and an
  idle time is enforced.
- The pool dials outside its lock.
- Control frames have their own queue. Peer control frames are rate-limited.
- Chunked trailers are capped. The response head and the CONNECT reply have deadlines.
- The client header block limit and the response decode limit are configurable.

Server:

- A handler that raises an error is answered with a 500 response or a reset.
- A request head with END_STREAM and a declared content-length is reset.
- A maximum handler time is enforced (`MaxHandlerTimeMs`).
- The WebSocket byte budget, the session count and the early bytes are bounded.
  A WebSocket host allow-list is checked.
- The chunk size line refuses CR, LF and NUL.
- A server-wide HTTP/1.1 body budget is enforced.
- The rapid reset gaps are closed. The reset bucket costs are checked, and the
  header table size is bounded.
- The request pseudo-headers of RFC 9113 section 8.3.1 are checked.

Follow-up work on the same review:

- Client: a receive queue that overflows ends only its own stream with a flow-control error.
  The queue is a lock-free single-producer single-consumer ring with a frame cap of 1024 frames
  and a byte cap. The consumer side raises an error when a second reader enters.
- Client: `ReadAllBodyBytes`, `ReadText` and `TResponseReader<T>.Read` have overloads with a byte
  cap.
- Client: an HTTP/1.1 or TLS connection that holds unread input is not reused. A TLS 1.3 session
  ticket alone does not count as unread input. Both TLS engines report pending plaintext.
- Client: an HTTP/1 response that needed header unfolding is never reused. A fold in a framing or
  hop-by-hop header is refused. An empty or repeated `Transfer-Encoding` is refused.
- Client: the HTTP/1 SSE idle time (`SseMaxIdleTimeMs`) bounds each body read.
- Client: the pool waits for a dial with a per-origin event and not with sleep polling. The pool,
  the HTTP/2 connection, the HTTP/1 pooled connection and the WebSocket close their sockets with
  no pool, encoder or send lock held. A close that runs on the reader thread of the connection
  does not join that thread. The document of the transport describes the lock levels.
- Client: a TLS alert read after a failed write no longer holds the session lock.
- Server: a handler that returns without `Finish` is answered with a 500 or a reset on HTTP/2, and
  with a 500 and a close, or a cut response, on HTTP/1.
- Server: a detached handler (for example a WebSocket) is not expired by `MaxHandlerTimeMs`.
- Server: the `:path` rule follows Go. Control bytes and DEL are refused. A space and bytes above
  0x7E are accepted. A `%` needs two hexadecimal digits.
- Server: a request with a `Transfer-Encoding` that does not end in `chunked` gets 400.
- Server: the async server no longer drops the first output of a connection when the read thread
  closes the connection while another thread holds output that it took from the connection core.

### Behavior changes

- Redirect policy: the default policy is `rpAnyHost`. Credential headers are
  removed on a change of origin.
- Decoding: the client decodes a response body only when the request has an
  `accept-encoding` header.
- Header limit: the client default limit for a response header list is 128 KiB
  (131072 bytes). The server default is unchanged at 64 KiB (65536 bytes).
- URL parsing: the client refuses a backslash, a space, a control byte and a zone
  identifier. A fragment is not sent on the wire. A query-only URL is sent as
  `/?query`.
- HTTP/1 response parsing: a bare LF or a bare CR is an error. Whitespace before a
  colon is an error. `Content-Length` takes digits only. A `Transfer-Encoding` other
  than `chunked` is an error. A response can carry at most 16 interim (1xx)
  responses. The response head has one deadline. Chunked trailers are limited to
  256 lines and 64 KiB.
- Request validation on the server: a request with an invalid `:path`, `:method`,
  `host` or `:authority` is refused.
- SSE: the default idle time is 10 minutes (`SseMaxIdleTimeMs` 600000). The
  default line limit is 32 MiB and the default event limit is 64 MiB. The default
  retry cap is 10 minutes.
- New defaults: `MaxDecodeRatio` 1000 (client), `MaxWsSessions` 5000 (server) and
  `MaxBodyBytesInFlight` 256 MiB (server).
- Reset bucket: the reset bucket costs before and after dispatch must be at least 1.
  The header table size is at most 16 MiB (16777216 bytes).
- Pool: one dial in flight is allowed for each origin and route.
- Control frames: the client keeps control frames in their own queue of 1000
  frames. A full queue is a connection error. Peer frames are rate-limited by type.
- Handlers: on HTTP/1 a handler that writes its whole body and returns without `Finish` now gets
  its response cut and the connection closed. Before, the server finished the response for it.
- HTTP/1 SSE: a stream ends after `SseMaxIdleTimeMs` of silence. Before, it ended at the socket
  timeout.
- Server `:path`: a space and bytes above 0x7E are accepted, as in Go. A `%` that does not have
  two hexadecimal digits after it is refused.
- Server `Transfer-Encoding`: a value that does not end in `chunked`, such as `gzip`, gets 400
  and not 501.
- Receive queue: a stream that receives more than 1024 frames before the reader takes them gets a
  stream error. A queue that passes its byte cap does the same. Before, the whole connection failed.
- Pool: a waiter on a full connection cap can wait up to one 50 ms slice for a wake-up.

### Test counts

Counts on the integration branch. All runs had 0 errors and 0 failures.

- macOS: common 301 tests, client 1080 tests (the server suite has 899 tests).
- Linux x86-64 (Ubuntu 24.04, FPC 3.2.4, idle host): common 301, client 1080, API 16, full
  server suite 899 (about 255 s, so `TEST_TIMEOUT` above the default 180 s is needed for the
  server suite), TLS client 22 cases, OpenSSL session 140 cases, tlslib session 88 cases, TLS server
  13. The source check and the documentation check pass.
- Linux, ring stress: the lock-free ring passes 20 million items, on an idle host and under 14 busy
  loops.
- Linux, 14 busy loops on a 16-core host: 200 runs of the abuse test class all passed. Before the
  fix of the server stall, about 3 runs in 100 failed.
- Validation gates on Linux (a throwaway container with the host Docker socket, an open-file limit
  of 65536 and the repository mounted at the same path as on the host): sanity, interop (13 passed,
  1 skipped), SSE, proxy, WebSocket, Autobahn (296 OK, 3 informational, 2 non-strict, as the gate
  expects), cleartext, mTLS, server conformance, server fast, server TLS live, server mTLS live,
  server WebSocket over HTTP/1 and over HTTP/2, server SSE and server abuse passed. The gates
  `validate:client:proxy:real` (65 pass, 0 fail, 3 skip) and `validate:client:mtls-real` (nginx,
  Apache httpd and Caddy) ran from the macOS host. They copy the tree to the Linux host over `ssh`
  and run their containers there. Both passed. The interop and Autobahn gates need a container
  with host networking. The harness
  gate (`validate:client:harness`) ran 32 minutes and passed: PASS=69, FAIL=0, CLASS-DIFF=15,
  UNKNOWN=62, INFRASTRUCTURE=0. A CLASS-DIFF case is one where the reference client gives no
  verdict and the client reports a connection error; an UNKNOWN case has no verdict from the
  reference either. Between two full runs a few cases moved between BETTER and CLASS-DIFF. Run alone,
  those cases give the same result on the code from before the follow-up work and on the final code,
  so the movement comes from the interaction of the cases in a full run. All 19 gates passed.

### Fixes found by the Linux load runs

These three faults exist in the code from before this work.

- Client: a read that timed out after it had consumed some bytes lost those bytes, and the reader
  then continued in the middle of a frame. A frame that arrived with a gap of more than the 20 ms
  poll could break the connection. A read now returns the bytes it has, and a frame that does not
  complete within the socket read timeout fails the connection. Readers of the client
  socket interface now see a short count where they saw a timeout.
- Client WebSocket: a peer close frame that arrived between the local close frame and the local
  state change made the close look remote. The reader now reads the state under the send lock.
- Server (async): a connection that received a flood right after its preface could lose its
  SETTINGS and GOAWAY frames and get a reset. A thread of the handler pool took the output from the
  connection core to send it, and the read thread decided at the same moment that the drained
  connection was finished and closed it. The bytes were in neither queue. The close is now
  deferred while a send holds output. About 3 in 100 loaded runs of the abuse tests failed
  before the fix, and 200 of 200 passed after it.

### Known open items

- A handler that is detached on HTTP/1 in the same moment as the handler time limit can still get
  a 503 in the window between two lock sections. A detached handler past the limit still counts in
  the stuck count until it returns.
- A deferred close of the async server goes through `ConnectionRemove`, so it emits no close trace
  line and no `ConnectionLost` event.
- `TResponseReader<Int64>.Read` with a plain `Int64` variable may be ambiguous between the value
  overload and the byte cap overload. No test covers an `Int64` specialization.

The follow-up recommendations are listed in the project notes.

## 0.30.0 — 2026-11-12 (source release)

- Client and server source now share one repository and the common protocol
  units.
- The public entry units are `Http2.Common`, `Http2.Client`, and
  `Http2.Server`.
- Client transport, HTTP/1 body, stream types, and API/pool implementation
  have separate units. The `Http2` client umbrella is removed.
- Common, client, server, and optional client Readers Lazarus packages use
  version 0.30.0.
- The root build driver provides component builds, unit and API tests,
  in-process integration checks, examples, package checks, source checks,
  documentation checks, and explicit validation gates.
- Common, API, facade, local integration, server TLS, and server mTLS results
  are recorded in the [current verification record](doc/verification/current-status.md).
- The default client runner passes 854 registered cases on macOS and on Linux,
  with no error and no failure. The full server unit suite passes 775 tests on
  Linux. The full server unit suite has no completed run on macOS, because it
  does not finish in the time limit on the development host.
- The server and the client support Unix domain sockets: `WithUnixSocket` on
  both factories, `WithUnixSocketMode` on the server, and `WithUnixProxy` on the
  client. Results are in the
  [Linux validation record](doc/verification/linux-validation-2026-11-20.md).
- The client inbound queues are unbounded, so a large request body echo no longer
  stalls the connection reader or fails with a flow-control timeout.
- The Unix socket suites and the unfiltered common, client, integration and
  server targets pass on Linux amd64.
- Load checks, independent external conformance checks, and the full server
  unit run on macOS remain open.

This release is a source release. It has no binary artifacts. The client 0.23.0
and server 0.29.0 records remain historical source package histories at
[doc/README.md](doc/README.md).
