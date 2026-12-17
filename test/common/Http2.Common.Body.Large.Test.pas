{**
---
license: Apache-2.0 OR (LGPL-2.1-only WITH Independent-modules-exception)
copyright: Copyright 2026 Liam Seamus Coughlin
keywords: body_reader, body_writer, xml, json, text, large, test
notes:
  - This test reads a body of about 20 MB through each format helper, in chunks of cReadChunkBytes.
  - The XML document holds 40 parts of 512 KiB each. The JSON document holds one string of 20 MiB.
---
}
unit Http2.Common.Body.Large.Test;

{$mode delphi}{$H+}

interface

uses
  SysUtils, Classes, fpcunit, testregistry, fpjson, jsonparser, DOM,
  Http2.Common.Body, Http2.Common.Body.Text, Http2.Common.Body.Json,
  Http2.Common.Body.Xml, Http2.Common.Body.Fixtures;

const
  /// the number of parts of the large XML document
  cLargeParts = 40;
  /// the octets of the text of one part of the large XML document
  cLargePartOctets = 512 * 1024;

type
  TCountingXmlReader = class(TBodyReaderBase)
  public
    Data: TBytes;
    Position: Integer;
    function Read(var Buffer; const Count: Integer): Integer; override;
    function ReadChunk(const Buffer: TStream): Boolean; override;
  end;

  TBodyLargeTest = class(TTestCase)
  published
    procedure TestTwentyMegabyteXml;
    procedure TestXmlLimitAndDoctype;
    procedure TestLongXmlDeclaration;
    procedure TestXmlReaderErrors;
    procedure TestTwentyMegabyteJson;
    procedure TestTwentyMegabyteText;
  end;

implementation

function TCountingXmlReader.Read(var Buffer; const Count: Integer): Integer;
begin
  Result := Length(Data) - Position;
  if Result > Count then Result := Count;
  if Result > 0 then
  begin
    Move(Data[Position], Buffer, Result);
    Inc(Position, Result);
  end;
end;

function TCountingXmlReader.ReadChunk(const Buffer: TStream): Boolean;
var N: Integer;
begin
  N := Length(Data) - Position;
  if N > 0 then Buffer.WriteBuffer(Data[Position], N);
  Inc(Position, N);
  Result := N > 0;
end;

procedure TBodyLargeTest.TestTwentyMegabyteXml;
var
  LBytes: TBytes;
  LPart, LText: string;
  LDoc: TXMLDocument;
  LChild: TDOMNode;
  LIndex, LCount: Integer;
begin
  // build the document: an XML declaration, the parts, and the end of the root
  LPart := StringOfChar('x', cLargePartOctets);
  LText := '<?xml version="1.0" encoding="UTF-8"?><doc>';
  for LIndex := 1 to cLargeParts do
    LText := LText + '<part n="' + IntToStr(LIndex) + '">' + LPart + '</part>';
  LText := LText + '</doc>';
  Delete(LText, Pos(LPart, LText), Length(LText) - 20 * 1024 * 1024);
  LBytes := OctetsOf(LText);
  LText := '';
  AssertEquals('the document is 20 MiB', 20 * 1024 * 1024, Length(LBytes));

  LDoc := ReadXml(TStepReader.Create(LBytes, cReadChunkBytes));
  try
    LCount := 0;
    LChild := LDoc.DocumentElement.FirstChild;
    while LChild <> nil do
    begin
      Inc(LCount);
      LChild := LChild.NextSibling;
    end;
    AssertEquals('every part is in the document', cLargeParts, LCount);
    LChild := LDoc.DocumentElement.LastChild;
    AssertEquals('the text of a part is whole', cLargePartOctets,
      Length(LChild.TextContent));
  finally
    LDoc.Free;
  end;
end;

procedure TBodyLargeTest.TestXmlLimitAndDoctype;
var
  Text: string;
  Doc: TXMLDocument;
  Raised: Boolean;
  Reader: TCountingXmlReader;
  Hold: IBodyReader;
begin
  Text := '<?xml version="1.0" encoding="us-ascii"?><root/>';
  Text := Text + StringOfChar(' ', 20 * 1024 * 1024 + 1 - Length(Text));
  Reader := TCountingXmlReader.Create;
  Hold := Reader;
  Reader.Data := OctetsOf(Text);
  Raised := False;
  try
    Doc := ReadXml(Hold);
    Doc.Free;
  except
    on E: EBodyTooLarge do Raised := True;
  end;
  AssertTrue('the excess octet is rejected', Raised);
  AssertEquals('the input octets are counted', 20 * 1024 * 1024 + 1, Reader.Position);
  Raised := False;
  try
    Doc := ParseXml('<!DOCTYPE root><root/>');
    Doc.Free;
  except
    on E: EBodyFormatError do Raised := True;
  end;
  AssertTrue('doctype is rejected by ParseXml', Raised);
  Raised := False;
  try
    Doc := ReadXml(TStepReader.Create(OctetsOf('<!DOCTYPE root><root/>'), 1));
    Doc.Free;
  except
    on E: EBodyFormatError do Raised := True;
  end;
  AssertTrue('doctype is rejected by ReadXml', Raised);
end;

procedure TBodyLargeTest.TestLongXmlDeclaration;
var
  Text: string;
  Doc: TXMLDocument;
  Step: Integer;
  Natural: TCountingXmlReader;
  Hold: IBodyReader;
begin
  Text := '<?xml version="1.0"' + StringOfChar(' ', 18000) +
    'encoding="us-ascii"?><root/>';
  Natural := TCountingXmlReader.Create;
  Hold := Natural;
  Natural.Data := OctetsOf(Text);
  Doc := ReadXml(Hold);
  try
    AssertEquals('natural reader root', 'root', Doc.DocumentElement.NodeName);
  finally
    Doc.Free;
  end;
  for Step := 0 to 1 do
  begin
    Doc := ReadXml(TStepReader.Create(OctetsOf(Text), 1 + Step * (cReadChunkBytes - 1)));
    try
      AssertEquals('root', 'root', Doc.DocumentElement.NodeName);
    finally
      Doc.Free;
    end;
  end;
end;

procedure TBodyLargeTest.TestXmlReaderErrors;
var
  Reader: TCountingXmlReader;
  Hold: IBodyReader;
  Doc: TXMLDocument;
  Raised: Boolean;
begin
  Raised := False;
  try
    Doc := ReadXml(TFailingReader.Create(OctetsOf('<?xml version="1.0"?><r/>'), 3));
    Doc.Free;
  except
    on E: TProbeError do Raised := True;
  end;
  AssertTrue('prolog reader error passes through', Raised);
  Reader := TCountingXmlReader.Create;
  Hold := Reader;
  Reader.Data := OctetsOf('<!DOCTYPE root><root/>' + StringOfChar(' ', 100000));
  Raised := False;
  try
    Doc := ReadXml(Hold);
    Doc.Free;
  except
    on E: EBodyFormatError do Raised := True;
  end;
  AssertTrue('doctype rejected', Raised);
  AssertTrue('tail remains unread', Reader.Position < Length(Reader.Data));
end;

procedure TBodyLargeTest.TestTwentyMegabyteJson;
var
  LText: string;
  LBytes: TBytes;
  LData: TJSONObject;
  LValue: string;
begin
  LText := '{"text":"' + StringOfChar('y', 20 * 1024 * 1024 - Length('{"text":"","n":7}')) + '","n":7}';
  LBytes := OctetsOf(LText);
  LText := '';
  AssertEquals('the JSON is 20 MiB', 20 * 1024 * 1024, Length(LBytes));
  LData := ReadJsonObject(TStepReader.Create(LBytes, cReadChunkBytes));
  try
    LValue := LData.Get('text', '');
    AssertEquals('the string is whole', 20 * 1024 * 1024 - Length('{"text":"","n":7}'), Length(LValue));
    AssertEquals('the member after it is read', 7, LData.Get('n', -1));
  finally
    LData.Free;
  end;
end;

procedure TBodyLargeTest.TestTwentyMegabyteText;
var
  LText, LBack: string;
  LOctets: TBytes;
begin
  LText := StringOfChar('t', 20 * 1024 * 1024);
  LOctets := DrainWriter(TextBodyWriter(LText));
  LBack := ReadText(TStepReader.Create(LOctets, cReadChunkBytes));
  AssertEquals('the text is whole', Length(LText), Length(LBack));
  AssertTrue('the text is the same', LText = LBack);
end;

initialization
  RegisterTest(TBodyLargeTest);

end.
