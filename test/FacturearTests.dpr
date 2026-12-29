{
  Necesita los dos servidores de esta carpeta andando:

    python mock_server.py          (o su URL en FACTUREAR_TEST_BASE_URL)
    python raw_server.py 8766      (o su URL en FACTUREAR_TEST_RAW_URL)

  Con el parametro utf8, en Free Pascal, los strings son UTF-8 como en un programa de Lazarus.
}
program FacturearTests;

{$IFDEF FPC}
  {$IFNDEF UNICODE}{$MODE DELPHI}{$ENDIF}
{$ENDIF}
{$APPTYPE CONSOLE}
{$H+}

uses
  Windows, SysUtils, Classes, Math,
  Facturear in '..\src\Facturear.pas';

const
  VECTOR_SIGNATURE = 't=1700000000,v1=2f31fa4796029b784fe9935a545ef51042e48ecc01c8635cd97ccb195532bbfa';

type
  ETest = class(Exception);
  TTest = procedure;

  { Status 0 es un corte: Body es el mensaje del error. }
  TAnswer = record
    Status: Integer;
    Body: string;
    Headers: string;
  end;

  { Contesta la lista de respuestas en orden y guarda los pedidos. }
  TScript = class(TInterfacedObject, IFacturearTransport)
  public
    Answers: array of TAnswer;
    Methods, Urls, Headers: TStringList;
    Bodies: array of TFacturearBytes;
    constructor Create;
    destructor Destroy; override;
    function Send(const Method, Url, RequestHeaders: string; const Body: TFacturearBytes; TimeoutMs: Integer): TFacturearResponse;
    function Header(Call: Integer; const Name: string): string;
  end;

  { Un pedido desde otro hilo, sin CoInitialize. }
  TWorker = class(TThread)
  protected
    procedure Execute; override;
  public
    BatchId, Error: string;
  end;

var
  BaseUrl, RawUrl: string;
  Api: IFacturear;
  Failures: Integer;

{ ---- Herramientas ---- }

procedure Fail(const Text: string);
begin
  raise ETest.Create(Text);
end;

procedure Check(Condition: Boolean; const Text: string);
begin
  if not Condition then
    Fail(Text);
end;

procedure Equal(const Expected, Actual: string);
begin
  if Expected <> Actual then
    Fail('esperaba "' + Expected + '" y vino "' + Actual + '"');
end;

procedure EqualInt(Expected, Actual: Int64);
begin
  Equal(IntToStr(Expected), IntToStr(Actual));
end;

procedure Contains(const Part, Whole: string);
begin
  if Pos(Part, Whole) = 0 then
    Fail('"' + Whole + '" no contiene "' + Part + '"');
end;

procedure Run(const Name: string; Test: TTest);
begin
  try
    Test;
    WriteLn('ok    ', Name);
  except
    on E: Exception do
    begin
      Inc(Failures);
      WriteLn('FALLA ', Name, ': ', E.ClassName, ': ', E.Message);
    end;
  end;
end;

function Env(const Name, Default: string): string;
begin
  Result := SysUtils.GetEnvironmentVariable(Name);
  if Result = '' then
    Result := Default;
end;

{ Un caracter por su codigo: este archivo es ASCII. }
function U(Code: Word): string;
var
  Wide: WideString;
begin
  Wide := WideChar(Code);
  Result := string(Wide);
end;

function AnaNandu: string;
begin
  Result := 'Ana ' + U($D1) + 'and' + U($FA);
end;

function Simple(Total: Currency; const Description: string = ''): IFacturearCreateInvoice;
begin
  Result := NewInvoice;
  Result.ImpTotal := Total;
  if Description <> '' then
    Result.Description := Description;
end;

function Bytes(const Text: string): TFacturearBytes;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(Text));
  for I := 1 to Length(Text) do
    Result[I - 1] := Ord(Text[I]);
end;

function Client(const ApiKey: string; MaxRetries: Integer = 3): IFacturear;
begin
  Result := NewFacturear(ApiKey, BaseUrl, 30000, MaxRetries);
end;

function Answer(Status: Integer; const Body: string = ''; const Headers: string = ''): TAnswer;
begin
  Result.Status := Status;
  Result.Body := Body;
  Result.Headers := Headers;
end;

function QueuedAnswer: TAnswer;
begin
  Result := Answer(200, '{"status":"processing","batchId":"bat_1"}');
end;

{ El que llama guarda Hold: es lo que mantiene vivo el TScript. }
function Isolated(const Answers: array of TAnswer; out Script: TScript; out Hold: IFacturearTransport;
  MaxRetries: Integer = 0; const ApiKey: string = 'test_sk_mock'): IFacturear;
var
  I: Integer;
begin
  Script := TScript.Create;
  Hold := Script;
  SetLength(Script.Answers, Length(Answers));
  for I := 0 to High(Answers) do
    Script.Answers[I] := Answers[I];
  Result := NewFacturear(ApiKey, 'https://www.facture.ar', 30000, MaxRetries, Hold);
end;

constructor TScript.Create;
begin
  inherited Create;
  Methods := TStringList.Create;
  Urls := TStringList.Create;
  Headers := TStringList.Create;
end;

destructor TScript.Destroy;
begin
  Methods.Free;
  Urls.Free;
  Headers.Free;
  inherited Destroy;
end;

function TScript.Send(const Method, Url, RequestHeaders: string; const Body: TFacturearBytes; TimeoutMs: Integer): TFacturearResponse;
var
  Next: TAnswer;
begin
  if Methods.Count >= Length(Answers) then
    raise ETest.Create('un pedido de mas: ' + Method + ' ' + Url);
  Next := Answers[Methods.Count];
  SetLength(Bodies, Methods.Count + 1);
  Bodies[Methods.Count] := Body;
  Methods.Add(Method);
  Urls.Add(Url);
  // Los saltos de linea, con otro caracter: cada pedido es un renglon
  Headers.Add(StringReplace(RequestHeaders, #13#10, #1, [rfReplaceAll]));
  if Next.Status = 0 then
    raise Exception.Create(Next.Body);
  Result.Status := Next.Status;
  Result.Headers := Next.Headers;
  Result.Body := Bytes(Next.Body);
end;

function TScript.Header(Call: Integer; const Name: string): string;
var
  Request: TFacturearResponse;
begin
  Request.Headers := StringReplace(Headers[Call], #1, #13#10, [rfReplaceAll]);
  Result := HeaderValue(Request, Name);
end;

procedure TWorker.Execute;
begin
  try
    BatchId := Api.Invoices.Create(Simple(1)).BatchId;
  except
    on E: Exception do
      Error := E.ClassName + ': ' + E.Message;
  end;
end;

{ ---- Contra mock_server.py ---- }

procedure EmiteYEsperaElCae;
var
  Invoice: TFacturearInvoice;
begin
  Invoice := Api.Invoices.CreateAndWait(Simple(15000, 'Clase de guitarra'), NEW_KEY, 60000, 10);
  Equal('success', Invoice.Status);
  Equal('homologation', Invoice.Environment);
  Check(Invoice.Amount = 15000, 'el importe');
  Check(Invoice.VoucherNumber > 0, 'el numero');
  EqualInt(FACTURA_C, Invoice.InvoiceType);
  Equal('75123456789012', CaeOf(Invoice).Cae);
  Equal('20270110', CaeOf(Invoice).ExpiresAt);
  Equal('20111111112', Invoice.Json['cuit']['number'].AsString);
  Equal(Invoice.Json.ToJson, Api.Invoices.Get(Invoice.Id).Json.ToJson);
end;

procedure LaMismaClaveNoDuplica;
var
  Key: string;
  First, Second: TFacturearQueued;
begin
  Key := NewIdempotencyKey;
  First := Api.Invoices.Create(Simple(100), Key);
  Second := Api.Invoices.Create(Simple(100), Key);
  Equal(First.BatchId, Second.BatchId);
  Check(not First.Replayed and Second.Replayed, 'replayed');
  Equal(Key, Second.IdempotencyKey);
  try
    Api.Invoices.Create(Simple(200), Key);
    Fail('acepto la misma clave con otro cuerpo');
  except
    on E: EFacturearApi do
    begin
      EqualInt(422, E.Status);
      Equal('IDEMPOTENCY_KEY_REUSED', E.Code);
      Equal(Key, E.IdempotencyKey);
    end;
  end;
end;

procedure ReintentaSinDuplicar;
begin
  Check(not Api.Invoices.Create(Simple(1, 'flaky')).Replayed, 'flaky');
  Check(not Api.Invoices.Create(Simple(1, 'rate')).Replayed, 'rate');
  // La primera vez se encolo y se corto la conexion: el reintento recibe esa misma respuesta
  Check(Api.Invoices.Create(Simple(1, 'drop')).Replayed, 'drop');
end;

procedure UnCorteAvisaConLaClave;
var
  Key: string;
begin
  // Sin clave propia, el error trae la que genero el SDK: reintentar con esa no duplica
  try
    Client('test_sk_mock', 0).Invoices.Create(Simple(1, 'drop'));
    Fail('no aviso del corte');
  except
    on E: EFacturearConnection do
      Check(Api.Invoices.Create(Simple(1, 'drop'), E.IdempotencyKey).Replayed, 'duplico la factura');
  end;
  Key := NewIdempotencyKey;
  try
    Client('test_sk_mock', 0).Invoices.Create(Simple(1, 'drop'), Key);
    Fail('no aviso del corte');
  except
    on E: EFacturearConnection do
    begin
      Equal(Key, E.IdempotencyKey);
      Check(E.Cause <> '', 'falta la causa');
      Contains('127.0.0.1', E.Message);
    end;
  end;
end;

procedure UnRechazoTraeElMotivo;
begin
  try
    Api.Invoices.CreateAndWait(Simple(1, 'reject'), 'pedido-8', 60000, 10);
    Fail('no aviso del rechazo');
  except
    on E: EFacturearRejected do
    begin
      EqualInt(1, Length(E.Messages));
      Equal('10016', Copy(E.Messages[0], 1, 5));
      Equal('10016', Copy(E.Message, 1, 5));
      Equal('bat_', Copy(E.BatchId, 1, 4));
      Equal('error', E.Item.Status);
      Equal('pedido-8', E.IdempotencyKey);
    end;
  end;
end;

procedure SiElLoteNoTerminaAvisa;
begin
  try
    Api.Invoices.CreateAndWait(Simple(1, 'stuck'), 'pedido-9', 30, 10);
    Fail('no aviso de la espera agotada');
  except
    on E: EFacturearBatchTimeout do
    begin
      Equal('bat_', Copy(E.BatchId, 1, 4));
      Contains('no emitas la factura de nuevo: todav' + U($ED) + 'a puede salir autorizada', E.Message);
      Equal('pedido-9', E.IdempotencyKey);
    end;
  end;
end;

procedure LosErroresTraenCodigoYQueHacer;
begin
  try
    Api.Invoices.Create(Simple(1, 'plan'));
    Fail('acepto sin plan');
  except
    on E: EFacturearApi do
    begin
      EqualInt(403, E.Status);
      Equal('PLAN_REQUIRED', E.Code);
      Equal('https://www.facture.ar/app/planes', E.Body['upgradeUrl'].AsString);
      Equal('Revis' + U($E1) + ' el pedido.', E.Resolution);
      Equal('Tu plan no incluye la API en producci' + U($F3) + 'n', E.Message);
    end;
  end;
  try
    Api.Invoices.Create(Simple(0));
    Fail('acepto un total en cero');
  except
    on E: EFacturearApi do
    begin
      EqualInt(400, E.Status);
      EqualInt(1, E.Details.Count);
    end;
  end;
  try
    Client('mala').Invoices.List;
    Fail('acepto una clave mala');
  except
    on E: EFacturearApi do
    begin
      EqualInt(401, E.Status);
      Equal('unauthorized', E.Code);
    end;
  end;
end;

procedure Lotes;
var
  Queued: TFacturearQueued;
  Batch: TFacturearBatch;
  Page: TFacturearBatchList;
  Failed, I: Integer;
begin
  Queued := Api.Invoices.CreateBatch([Simple(10), Simple(20, 'reject')]);
  Check(Queued.Batch and (Queued.Count = 2), 'el lote');
  EqualInt(1, Api.Batches.Add(Queued.BatchId, [Simple(30)]).Count);
  Batch := Api.Batches.Wait(Queued.BatchId, 60000, 10);
  Equal('completed_with_errors', Batch.Status);
  EqualInt(3, Batch.TotalItems);
  EqualInt(2, Batch.SuccessfulItems);
  EqualInt(1, Batch.FailedItems);
  Failed := -1;
  for I := 0 to High(Batch.Items) do
    if Batch.Items[I].Status = 'error' then
      Failed := I;
  EqualInt(1, Failed);
  Equal('10016', Copy(ErrorMessagesOf(Batch.Items[Failed])[0], 1, 5));
  Equal('pending', Api.Batches.RetryItem(Batch.Id, Batch.Items[Failed].Id).NewStatus);
  Equal('completed', Api.Batches.Wait(Batch.Id, 60000, 10).Status);
  Page := Api.Batches.List(1, 1);
  EqualInt(1, Length(Page.Batches));
  EqualInt(1, Page.Pagination.Limit);
end;

procedure ListarPdfXmlMailYAnular;
var
  Datos: IFacturearCreateInvoice;
  Invoice: TFacturearInvoice;
  Filter: TFacturearInvoiceFilter;
  Page: TFacturearInvoiceList;
  Pdf: TFacturearBytes;
  Receptor, FileName: string;
  Stream: TFileStream;
begin
  // El receptor es unico para que otra corrida contra el mismo mock no cambie el resultado
  Receptor := AnaNandu + ' ' + NewIdempotencyKey;
  Datos := Simple(500);
  Datos.ClientName := Receptor;
  Invoice := Api.Invoices.CreateAndWait(Datos, NEW_KEY, 60000, 10);
  Equal(Receptor, Invoice.Json['feCAEReq']['clientName'].AsString);
  Filter.Receptor := Receptor;
  Filter.Status := 'success';
  Page := Api.Invoices.List(Filter, 1, 5);
  EqualInt(1, Length(Page.Invoices));
  Equal(Invoice.Id, Page.Invoices[0].Id);
  EqualInt(5, Page.Pagination.Limit);
  EqualInt(1, Page.Pagination.TotalCount);
  Check(not Page.Pagination.HasNextPage, 'hay una sola pagina');

  Pdf := Api.Invoices.Pdf(Invoice.Id);
  EqualInt(35, Length(Pdf));
  Check((Pdf[0] = Ord('%')) and (Pdf[1] = Ord('P')) and (Pdf[4] = Ord('-')), 'no es un PDF');
  FileName := 'facturear-test.pdf';
  SaveBytes(Pdf, FileName);
  Stream := TFileStream.Create(FileName, fmOpenRead);
  try
    EqualInt(Length(Pdf), Stream.Size);
  finally
    Stream.Free;
    SysUtils.DeleteFile(FileName);
  end;

  Contains('FECAESolicitarResponse', Api.Invoices.Xml(Invoice.Id));
  Equal('ana@example.com', Api.Invoices.Email(Invoice.Id, ['ana@example.com'])[0]);
  EqualInt(NOTA_CREDITO_C, Api.Invoices.VoidAndWait(Invoice.Id, NEW_KEY, 60000, 10).InvoiceType);
  try
    Api.Invoices.Void(Invoice.Id);
    Fail('anulo dos veces');
  except
    on E: EFacturearApi do
    begin
      EqualInt(409, E.Status);
      Check(E.Body['creditNoteId'].AsString <> '', 'falta creditNoteId');
    end;
  end;
end;

procedure Webhooks;
var
  Production: IFacturear;
  Created: TFacturearWebhook;
  Listed: TFacturearWebhookArray;
  Changes: IFacturearJson;
  I: Integer;
  Found: Boolean;
begin
  try
    Api.Webhooks.Create('https://example.com/facturear', [EVENT_INVOICE_COMPLETED]);
    Fail('una clave de prueba creo un webhook');
  except
    on E: EFacturearApi do
      Equal('TEST_KEY_READ_ONLY', E.Code);
  end;
  Production := Client('prod_sk_mock');
  Created := Production.Webhooks.Create('https://example.com/facturear', [EVENT_INVOICE_COMPLETED]);
  Equal('whsec_mock', Created.Secret);
  Equal(EVENT_INVOICE_COMPLETED, Created.Events[0]);
  Check(Created.IsActive, 'nace activo');
  Changes := JsonObject;
  Changes.Put('isActive', JsonBoolean(False));
  Changes.Put('headers', JsonNull);
  Check(not Production.Webhooks.Update(Created.Id, Changes).IsActive, 'sigue activo');
  Listed := Production.Webhooks.List;
  Found := False;
  for I := 0 to High(Listed) do
    Found := Found or (Listed[I].Id = Created.Id);
  Check(Found, 'no esta en la lista');
  Check(Production.Webhooks.Delete(Created.Id), 'no lo borro');
end;

procedure MandaTodosLosCampos;
var
  Datos: IFacturearCreateInvoice;
  Sent: IFacturearJson;
begin
  Datos := NewInvoice;
  Datos.ImpTotal := 12100.10;
  Datos.Cuit := '20111111112';
  Datos.CuitId := 'c1';
  Datos.Description := 'Venta';
  Datos.DocTipo := DOC_CUIT;
  Datos.DocNro := 20123456789;
  Datos.CondicionIVAReceptorId := 1;
  Datos.ClientName := AnaNandu;
  Datos.ClientAddress := 'Calle 1';
  Datos.CondicionVenta := 'contado';
  Datos.AddEmailTo('ana@example.com');
  Datos.AddEmailTo('eva@example.com');
  Datos.InvoiceType := FACTURA_B;
  Datos.PtoVta := 3;
  Datos.Concepto := 3;
  Datos.CbteFch := ArcaDate(EncodeDate(2026, 12, 28));
  Datos.FchServDesde := '20261201';
  Datos.FchServHasta := '20261231';
  Datos.FchVtoPago := '20270110';
  Datos.MonId := 'DOL';
  Datos.MonCotiz := 1450.123456;
  Datos.ExportData.Kind := 2;
  Datos.ExportData.Country := 212;
  Datos.ExportData.CountryCuit := 55000002126;
  Datos.ExportData.TaxId := '12-3';
  Datos.ExportData.ClientAddress := '1 Main St';
  Datos.ExportData.Language := 2;
  Datos.ExportData.PaymentDate := '20270110';
  Datos.ExportData.PaymentTerms := '30 dias';
  Datos.ExportData.Incoterms := 'FOB';
  Datos.ExportData.IncotermsDetail := 'Buenos Aires';
  Datos.ExportData.Permit := 'N';
  Datos.ExportData.PaidInSameCurrency := True;
  Datos.ExportData.CommercialNotes := 'Nada';
  Datos.ImpNeto := 10000.10;
  Datos.ImpIVA := 2100;
  Datos.ImpTrib := 0;
  Datos.ImpTotConc := 0;
  Datos.ImpOpEx := 0;
  Datos.AddIva(IVA_21, 10000.10, 2100);
  Datos.AddTributo(7, 'IIBB', 10000, 3.5, 350);
  Datos.AddOpcional('2101', '0000003100000000000001');
  Datos.AddComprador(DOC_CUIT, 20123456789, 100);
  Datos.SetPeriodoAsoc('20261201', '20261231');
  Datos.AddActividad(620100);
  Datos.AddItem('Clase', 0.1, 100000.123456, 0, 10.5, 10000);
  Datos.AddCbteAsoc(FACTURA_B, 3, 12, '20111111112', '20261201');
  Datos.AddCbteAsoc(FACTURA_B, 3, 13);
  // El mock rechaza cualquier campo que no conozca y devuelve lo que recibio
  Sent := Api.Invoices.CreateAndWait(Datos, NEW_KEY, 60000, 10).Json['feCAEReq'];
  EqualInt(34, Sent.Count);
  Equal(Datos.Json.ToJson, Sent.ToJson);
  Equal('{"impTotal":12100.1,"cuit":"20111111112","cuitId":"c1","description":"Venta","docTipo":80,"docNro":20123456789,' +
    '"condicionIVAReceptorId":1,"clientName":"' + AnaNandu + '","clientAddress":"Calle 1","condicionVenta":"contado",' +
    '"emailTo":["ana@example.com","eva@example.com"],"invoiceType":6,"ptoVta":3,"concepto":3,"cbteFch":"20261228",' +
    '"fchServDesde":"20261201","fchServHasta":"20261231","fchVtoPago":"20270110","monId":"DOL","monCotiz":1450.123456,' +
    '"export":{"kind":2,"country":212,"countryCuit":55000002126,"taxId":"12-3","clientAddress":"1 Main St","language":2,' +
    '"paymentDate":"20270110","paymentTerms":"30 dias","incoterms":"FOB","incotermsDetail":"Buenos Aires","permit":"N",' +
    '"paidInSameCurrency":true,"commercialNotes":"Nada"},"impNeto":10000.1,"impIVA":2100,"impTrib":0,"impTotConc":0,"impOpEx":0,' +
    '"iva":[{"id":5,"baseImp":10000.1,"importe":2100}],"tributos":[{"id":7,"desc":"IIBB","baseImp":10000,"alic":3.5,"importe":350}],' +
    '"opcionales":[{"id":"2101","valor":"0000003100000000000001"}],"compradores":[{"docTipo":80,"docNro":20123456789,"porcentaje":100}],' +
    '"periodoAsoc":{"fchDesde":"20261201","fchHasta":"20261231"},"actividades":[{"id":620100}],' +
    '"items":[{"description":"Clase","quantity":0.1,"unitPrice":100000.123456,"discount":0,"ivaRate":10.5,"subtotal":10000}],' +
    '"cbtesAsoc":[{"tipo":6,"ptoVta":3,"nro":12,"cuit":"20111111112","cbteFch":"20261201"},{"tipo":6,"ptoVta":3,"nro":13}]}', Datos.Json.ToJson);
end;

procedure DesdeOtroHilo;
var
  Worker: TWorker;
begin
  Worker := TWorker.Create(False);
  try
    Worker.WaitFor;
    Equal('', Worker.Error);
    Equal('bat_', Copy(Worker.BatchId, 1, 4));
  finally
    Worker.Free;
  end;
end;

{ ---- Contra raw_server.py ---- }

procedure LosBytesSalenComoCorresponde;
var
  Raw: IFacturear;
  Datos: IFacturearCreateInvoice;
  Echo: IFacturearJson;
begin
  Raw := NewFacturear(' test_sk_mock'#13#10, RawUrl + '/echo/', 5000, 0);
  Datos := NewInvoice;
  Datos.ImpTotal := 0.1 + 0.2;
  Datos.DocNro := 20111111112;
  Datos.ClientName := AnaNandu;
  Datos.Json.Put('campoNuevo', ParseJson('"\ud83d\ude00 \"\\\n"'));
  Echo := Raw.Invoices.Create(Datos, 'pedido-1').Json;
  Equal('POST', Echo['method'].AsString);
  Equal('/echo/api/invoices', Echo['path'].AsString);
  Check(Echo['body'].AsWideString = WideString('{"impTotal":0.3,"docNro":20111111112,"clientName":"Ana ') + WideChar($D1) + 'and' + WideChar($FA) +
    '","campoNuevo":"' + WideChar($D83D) + WideChar($DE00) + ' \"\\\u000A"}', 'el cuerpo: ' + Echo['body'].AsString);
  Equal('test_sk_mock', Echo['headers']['x-api-key'].AsString);
  Equal('pedido-1', Echo['headers']['idempotency-key'].AsString);
  Equal('application/json', Echo['headers']['content-type'].AsString);
  Equal('application/json', Echo['headers']['accept'].AsString);
  Equal('facturear-delphi/' + FACTUREAR_VERSION, Echo['headers']['user-agent'].AsString);

  Echo := Raw.Invoices.Get('a/b ' + U($F1)).Json;
  Equal('/echo/api/invoices/a%2Fb%20%C3%B1', Echo['path'].AsString);
  Check(not Echo['headers'].Has('content-type'), 'content-type sin cuerpo');
  Check(not Echo['headers'].Has('idempotency-key'), 'un GET no lleva clave');
  Echo := Raw.Invoices.Void('inv_1').Json;
  Equal('', Echo['body'].AsString);
  Equal('0', Echo['headers']['content-length'].AsString);
  Equal('4', Copy(Echo['headers']['idempotency-key'].AsString, 15, 1));  // UUID v4
end;

procedure NoSigueRedirecciones;
begin
  try
    NewFacturear('test_sk_mock', RawUrl + '/redirect', 5000, 3).Invoices.Create(Simple(1), 'pedido-2');
    Fail('siguio la redireccion');
  except
    on E: EFacturearApi do
    begin
      EqualInt(302, E.Status);
      Equal('http_302', E.Code);
      Equal('pedido-2', E.IdempotencyKey);
    end;
  end;
  EqualInt(0, ParseJson(NewFacturear('test_sk_mock', RawUrl).Request('GET', '/count').Body)['visits'].AsInteger);
end;

procedure ElTiempoMaximoIncluyeElCuerpo;
var
  Start: LongWord;
begin
  Start := GetTickCount;
  try
    NewFacturear('test_sk_mock', RawUrl + '/stall', 500, 0).Invoices.Create(Simple(1), 'pedido-3');
    Fail('no corto');
  except
    on E: EFacturearConnection do
      Equal('pedido-3', E.IdempotencyKey);
  end;
  Check(GetTickCount - Start < 5000, 'tardo demasiado');
end;

procedure SinServidorAvisa;
begin
  try
    NewFacturear('test_sk_mock', 'http://127.0.0.1:1', 5000, 0).Invoices.List;
    Fail('contesto alguien');
  except
    on E: EFacturearConnection do
    begin
      Contains('No hubo respuesta de 127.0.0.1:1', E.Message);
      Check(Pos('test_sk_mock', E.Message) = 0, 'la clave esta en el error');
    end;
  end;
end;

{ Dos servidores con TLS: Windows confia en el certificado de uno solo. }
procedure SoloCertificadosConfiables;
begin
  Equal('GET', NewFacturear('test_sk_mock', Env('FACTUREAR_TEST_TLS_TRUSTED_URL', ''), 5000, 0).Invoices.Get('inv_1').Json['method'].AsString);
  try
    NewFacturear('test_sk_mock', Env('FACTUREAR_TEST_TLS_UNTRUSTED_URL', ''), 5000, 0).Invoices.Get('inv_1');
    Fail('acepto un certificado en el que Windows no confia');
  except
    on E: EFacturearConnection do
      Check(E.Cause <> '', 'falta la causa');
  end;
end;

{ ---- Sin red ---- }

procedure VerificarLaFirma;
var
  Body: string;
  Raw: TFacturearBytes;
  Event: TFacturearWebhookEvent;

  procedure Rejected(const Content: TFacturearBytes; const Signature, Secret: string; Now: Int64 = 1700000100);
  begin
    try
      VerifyWebhook(Content, Signature, Secret, 300, Now);
      Fail('acepto la firma "' + Signature + '"');
    except
      on EFacturearWebhookSignature do;
    end;
  end;

begin
  // La n con tilde va en UTF-8: C3 B1
  Raw := Bytes('{"id":"evt_1","event":"invoice.completed","nota":"??"}');
  Raw[Length(Raw) - 4] := $C3;
  Raw[Length(Raw) - 3] := $B1;
  Event := VerifyWebhook(Raw, VECTOR_SIGNATURE, 'whsec_test', 300, 1700000100);
  Equal('evt_1', Event.Id);
  Equal(EVENT_INVOICE_COMPLETED, Event.Event);
  Equal(U($F1), Event.Json['nota'].AsString);

  // El mismo cuerpo en un string: con Unicode es el texto; en Delphi 7, los bytes
  if SizeOf(Char) = 1 then
    SetString(Body, PChar(@Raw[0]), Length(Raw))
  else
    Body := '{"id":"evt_1","event":"invoice.completed","nota":"' + U($F1) + '"}';
  Equal('evt_1', VerifyWebhook(Body, VECTOR_SIGNATURE, 'whsec_test', 300, 1700000100).Id);

  Equal('evt_1', VerifyWebhook(Raw, 't=1700000000, v1=00,v1=' + Copy(VECTOR_SIGNATURE, 17, 64), 'whsec_test', 300, 1700000100).Id);
  Equal('evt_1', VerifyWebhook(Raw, VECTOR_SIGNATURE, 'whsec_test', 0).Id);
  Rejected(Bytes('{"id":"evt_1"}'), VECTOR_SIGNATURE, 'whsec_test');
  Rejected(nil, VECTOR_SIGNATURE, 'whsec_test');
  Rejected(Raw, VECTOR_SIGNATURE, 'whsec_otro');
  Rejected(Raw, VECTOR_SIGNATURE, '');
  Rejected(Raw, VECTOR_SIGNATURE, 'whsec_test', 1700000301);
  Rejected(Raw, VECTOR_SIGNATURE, 'whsec_test', 1699999699);
  Rejected(Raw, VECTOR_SIGNATURE, 'whsec_test', 0);
  Rejected(Raw, '', 'whsec_test');
  Rejected(Raw, 't=1700000000', 'whsec_test');
  Rejected(Raw, 'v1=00', 'whsec_test');
  Rejected(Raw, 't=x,v1=zz', 'whsec_test');
end;

procedure SiFallaElSeguimientoConservaLaClave;
var
  Script: TScript;
  Hold: IFacturearTransport;
  Client: IFacturear;
  Failure: TAnswer;
  I: Integer;
begin
  for I := 1 to 4 do
  begin
    case I of
      1: Failure := Answer(0, 'corte');
      2: Failure := Answer(500);
      3: Failure := Answer(200, '<html>');
    else
      Failure := Answer(200, '{"id":"bat_1","status":"completed","items":[]}');
    end;
    try
      Isolated([QueuedAnswer, Failure], Script, Hold).Invoices.CreateAndWait(Simple(1), 'pedido-7');
      Fail('no fallo');
    except
      on E: EFacturear do
        Equal('pedido-7', E.IdempotencyKey);
    end;
    Client := Isolated([QueuedAnswer, Failure], Script, Hold);
    try
      Client.Invoices.VoidAndWait('inv_1');
      Fail('no fallo');
    except
      on E: EFacturear do
      begin
        EqualInt(36, Length(E.IdempotencyKey));
        Equal(Script.Header(0, 'Idempotency-Key'), E.IdempotencyKey);
      end;
    end;
  end;
  // Tambien si lo que falla es el ultimo paso, buscar la factura ya autorizada
  try
    Isolated([QueuedAnswer, Answer(200, '{"id":"bat_1","status":"completed","items":[{"status":"completed","responseBody":{"invoiceId":"inv_1"}}]}'),
      Answer(0, 'corte')], Script, Hold).Invoices.CreateAndWait(Simple(1), 'pedido-7');
    Fail('no fallo');
  except
    on E: EFacturearConnection do
      Equal('pedido-7', E.IdempotencyKey);
  end;
  Equal('https://www.facture.ar/api/invoices/inv_1', Script.Urls[2]);
end;

procedure UnaClaveInvalidaNoSeManda;
var
  Script: TScript;
  Hold: IFacturearTransport;
  Client: IFacturear;
  Key: string;
  I: Integer;
begin
  Client := Isolated([], Script, Hold);
  for I := 1 to 6 do
  begin
    case I of
      1: Key := '';
      2: Key := U($F1);
      3: Key := 'a'#10'b';
      4: Key := StringOfChar('x', 256);
      5: Key := '  ';
    else
      Key := NO_KEY;
    end;
    try
      Client.Invoices.Create(Simple(1), Key);
      Fail('acepto la clave ' + IntToStr(I));
    except
      on E: EFacturear do
        Contains('IdempotencyKey', E.Message);
    end;
  end;
  try
    Client.Request('POST', '/api/invoices', nil, '');
    Fail('Request acepto una clave vacia');
  except
    on E: EFacturear do
      Contains('IdempotencyKey', E.Message);
  end;
  EqualInt(0, Script.Methods.Count);
end;

procedure LaApiKeyNoApareceEnLosErrores;
var
  Script: TScript;
  Hold: IFacturearTransport;
begin
  try
    NewFacturear('test_sk_se'#10'creta');
    Fail('acepto una clave con un salto de linea');
  except
    on E: EFacturear do
    begin
      Check(Pos('creta', E.Message) = 0, 'muestra la clave');
      Contains('caracteres inv' + U($E1) + 'lidos', E.Message);
    end;
  end;
  try
    NewFacturear(' ');
    Fail('acepto una clave en blanco');
  except
    on E: EFacturear do
      Contains('Falta la API key', E.Message);
  end;
  EqualInt(0, Length(Isolated([Answer(200, '[]')], Script, Hold, 0, ' test_sk_mock'#10).Webhooks.List));
  Equal('test_sk_mock', Script.Header(0, 'x-api-key'));
  try
    Isolated([Answer(0, 'no se pudo mandar x-api-key: test_sk_mock')], Script, Hold).Invoices.List;
    Fail('no fallo');
  except
    on E: EFacturearConnection do
    begin
      Check(Pos('test_sk_mock', E.Message + E.Cause) = 0, 'muestra la clave');
      Equal('no se pudo mandar x-api-key: ***', E.Cause);
    end;
  end;
end;

procedure RespuestasRaras;
var
  Script: TScript;
  Hold: IFacturearTransport;
  Weird: string;
  I: Integer;
begin
  for I := 1 to 4 do
  begin
    case I of
      1: Weird := '<html>';
      2: Weird := '[]';
      3: Weird := '';
    else
      Weird := 'null';
    end;
    try
      Isolated([Answer(200, Weird)], Script, Hold).Invoices.Create(Simple(1), 'k');
      Fail('acepto ' + Weird);
    except
      on E: EFacturearApi do
      begin
        EqualInt(200, E.Status);
        Equal('http_200', E.Code);
        Equal('k', E.IdempotencyKey);
      end;
    end;
  end;
  try
    Isolated([Answer(200, '{}')], Script, Hold).Webhooks.List;
    Fail('acepto un objeto en vez de una lista');
  except
    on E: EFacturearApi do
      Equal('http_200', E.Code);
  end;
  try
    Isolated([Answer(302, '', 'Location: https://example.com')], Script, Hold, 3).Invoices.List;
    Fail('acepto una redireccion');
  except
    on E: EFacturearApi do
      Equal('http_302', E.Code);
  end;
  EqualInt(1, Script.Methods.Count);
  try
    Isolated([Answer(502)], Script, Hold).Invoices.List;
    Fail('acepto un 502');
  except
    on E: EFacturearApi do
    begin
      Equal('http_502', E.Code);
      Equal('HTTP 502', E.Message);
      Equal('', E.Resolution);
    end;
  end;
end;

procedure CuandoSeReintenta;
var
  Script: TScript;
  Hold: IFacturearTransport;
  Client: IFacturear;
begin
  // Un POST sin clave no se repite ante un 5xx ni un corte
  Client := Isolated([Answer(503), Answer(503), Answer(0, 'corte')], Script, Hold, 3);
  try
    Client.Invoices.Email('inv_1', ['ana@example.com']);
    Fail('no fallo');
  except
    on E: EFacturearApi do
      EqualInt(503, E.Status);
  end;
  try
    Client.Request('post', '/api/invoices/inv_1/email');
    Fail('no fallo');
  except
    on E: EFacturearApi do
      EqualInt(503, E.Status);
  end;
  try
    Client.Batches.RetryItem('bat_1', 'job_1');
    Fail('no fallo');
  except
    on E: EFacturearConnection do
      Equal('', E.IdempotencyKey);
  end;
  EqualInt(3, Script.Methods.Count);

  // Un GET si, y con una espera de cero respeta Retry-After
  Client := Isolated([Answer(503, '', 'Retry-After: 0'), Answer(429, '', 'retry-after: 0'), Answer(200, '[]')], Script, Hold, 3);
  EqualInt(0, Length(Client.Webhooks.List));
  EqualInt(3, Script.Methods.Count);

  // Un 429 que no dice cuanto esperar no se reintenta
  try
    Isolated([Answer(429)], Script, Hold, 3).Invoices.List;
    Fail('no fallo');
  except
    on E: EFacturearApi do
      EqualInt(429, E.Status);
  end;

  // Si se acaban los reintentos, el error es el ultimo
  try
    Isolated([Answer(503, '', 'Retry-After: 0'), Answer(500, '{"code":"ultimo"}')], Script, Hold, 1).Invoices.List;
    Fail('no fallo');
  except
    on E: EFacturearApi do
      Equal('ultimo', E.Code);
  end;
end;

procedure Un409EnCursoSeReintentaConLaMismaClave;
var
  Script: TScript;
  Hold: IFacturearTransport;
begin
  Equal('bat_1', Isolated([Answer(409, '{"code":"IDEMPOTENCY_KEY_IN_PROGRESS"}', 'Retry-After: 0'), QueuedAnswer], Script, Hold, 1)
    .Invoices.Create(Simple(1)).BatchId);
  EqualInt(2, Script.Methods.Count);
  EqualInt(36, Length(Script.Header(0, 'idempotency-key')));
  Equal(Script.Header(0, 'idempotency-key'), Script.Header(1, 'idempotency-key'));
  Equal('{"impTotal":1}', ParseJson(Script.Bodies[0]).ToJson);
  Equal(ParseJson(Script.Bodies[0]).ToJson, ParseJson(Script.Bodies[1]).ToJson);
end;

procedure MotivosDeUnItem;

  function Reasons(const ResponseBody: string): string;
  var
    Item: TFacturearBatchItem;
    Messages: TFacturearStringArray;
    I: Integer;
  begin
    Item.ResponseBody := ParseJson(ResponseBody);
    Messages := ErrorMessagesOf(Item);
    Result := '';
    for I := 0 to High(Messages) do
      Result := Result + '<' + Messages[I] + '>';
  end;

begin
  Equal('<a><b>', Reasons('{"errorMessages":["a","b"]}'));
  Equal('<a><{"code":1}>', Reasons('{"errorMessages":["a",{"code":1}]}'));
  Equal('<a>', Reasons('{"errorMessages":"a","error":"b"}'));
  Equal('<b>', Reasons('{"errorMessages":[],"error":"b"}'));
  Equal('<b>', Reasons('{"errorMessages":null,"error":"b"}'));
  Equal('', Reasons('{}'));
  Equal('', Reasons('null'));
  Equal('', Reasons('"texto"'));
end;

procedure SinCaeQuedaVacio;
var
  Invoice: TFacturearInvoice;
begin
  Invoice.Json := ParseJson('{"feCabResp":null}');
  Equal('', CaeOf(Invoice).Cae);
  Invoice.Json := ParseJson('{"feCabResp":{"FeDetResp":{"FECAEDetResponse":{"CAE":"1","CAEFchVto":"2"}}}}');
  Equal('1', CaeOf(Invoice).Cae);
  Equal('2', CaeOf(Invoice).ExpiresAt);
end;

procedure NumerosConComaDecimal;
var
  Total: Currency;
  Rate: Double;
begin
  Equal('1,5', FloatToStr(1.5));  // la configuracion regional de Argentina
  Equal('0.3', JsonMoney(0.1 + 0.2).ToJson);
  Equal('0.3', JsonNumber(0.1 + 0.2).ToJson);
  Equal('1210.5', JsonMoney(1210.5).ToJson);
  Equal('1210.5', JsonNumber(1210.5).ToJson);
  Equal('12100', JsonMoney(12100).ToJson);
  Equal('12100', JsonNumber(12100).ToJson);
  Equal('-0.0001', JsonMoney(-0.0001).ToJson);
  Equal('20111111112', JsonInteger(20111111112).ToJson);
  Equal('20111111112', JsonNumber(20111111112.0).ToJson);
  Total := ParseJson('9999999999999.99').AsCurrency;  // el maximo de ARCA no entra exacto en un Double
  Equal('9999999999999.99', JsonMoney(Total).ToJson);
  Check(ParseJson('-1210.50').AsCurrency = -1210.5, 'negativo');
  Check(ParseJson('0.00005').AsCurrency = 0.0001, 'redondeo');
  Check(ParseJson('1.21e3').AsCurrency = 1210, 'exponente');
  Rate := 1450.123456;
  Check(ParseJson('1450.123456').AsDouble = Rate, 'cotizacion');
  EqualInt(1200, ParseJson('1.2E+3').AsInteger);
  EqualInt(20111111112, ParseJson('20111111112').AsInteger);
  EqualInt(9007199254740993, ParseJson('9007199254740993').AsInteger);
  EqualInt(0, ParseJson('1e300').AsInteger);
  Check(ParseJson('1e300').AsCurrency = 0, 'fuera de rango');
  try
    JsonNumber(Infinity);
    Fail('acepto un infinito');
  except
    on E: EFacturear do
      Contains('infinito', E.Message);
  end;
  Equal('20270101', ArcaDate(EncodeDate(2027, 1, 1)));
end;

procedure LeerJson;
var
  Json: IFacturearJson;
  Name: string;
begin
  Json := ParseJson(' { "a" : [ 1 , { "b" : "x\u00d1\n\/" } , true , null , [ ] , { } ] , "a\u0062" : false , "r" : 1 , "r" : 2 } ');
  EqualInt(6, Json['a'].Count);
  Equal('x' + U($D1) + #10'/', Json['a'].Item(1)['b'].AsString);
  Check(Json['a'].Item(2).AsBoolean and not Json['ab'].AsBoolean and Json.Has('ab'), 'booleanos');
  Check(Json['a'].Item(3).Kind = jkNull, 'null');
  EqualInt(2, Json['r'].AsInteger);
  Equal('ab', Json.NameOf(1));
  // Lo que no esta es un null que se puede seguir encadenando
  Check(Json['no']['esta']['nada'].Kind = jkNull, 'encadenar');
  Equal('', Json['no'].AsString);
  Equal('[1,{"b":"x' + U($D1) + '\u000A/"},true,null,[],{}]', Json['a'].ToJson);
  Name := 'campo ' + U($F1);
  Json := JsonObject;
  Json.Put(Name, JsonInteger(1));
  Json.Put(Name, JsonText('"' + U($F1) + '"'));
  Equal('{"' + Name + '":"\"' + U($F1) + '\""}', Json.ToJson);
  Equal(Json.ToJson, ParseJson(Json.ToJson).ToJson);
end;

procedure CaracteresQueLaPaginaDeCodigosNoTiene;
var
  Raw: TFacturearBytes;
  Face: IFacturearJson;
begin
  Raw := Bytes('"a????b"');
  Raw[2] := $F0;
  Raw[3] := $9F;
  Raw[4] := $98;
  Raw[5] := $80;
  Face := ParseJson(Raw);
  Check(Face.AsWideString = ParseJson('"a\uD83D\uDE00b"').AsWideString, 'el par sustituto');
  Check(Face.AsWideString = WideString('a') + WideChar($D83D) + WideChar($DE00) + 'b', 'el texto');
  if SizeOf(Char) = 2 then
    EqualInt(4, Length(Face.AsString))
  else if Length(U($F1)) = 2 then
    EqualInt(6, Length(Face.AsString))  // los strings son UTF-8
  else
    Equal('a?b', Face.AsString);
end;

procedure RechazaLoQueNoEsJson;
const
  Bad: array[1..30] of string = ('', ' ', '{', '}', '[', '[1', '[1,', '[1,]', '[,1]', '{"a"}', '{"a":}', '{"a":1,}', '{a:1}', '{"a" 1}',
    '"a', '"\x"', '"\u12"', '"\u12g4"', '"'#10'"', '01', '1.', '.5', '-', '+1', '1e', 'tru', 'True', 'nullx', '1 2', '{"a":1}}');
var
  I: Integer;
begin
  for I := Low(Bad) to High(Bad) do
    try
      ParseJson(Bad[I]);
      Fail('acepto ' + Bad[I]);
    except
      on EFacturear do;
    end;
  try
    ParseJson(StringOfChar('[', 100000));
    Fail('acepto cien mil niveles');
  except
    on EFacturear do;
  end;
  EqualInt(1, ParseJson(StringOfChar('[', 50) + StringOfChar(']', 50)).Count);
end;

procedure FaltanDatos;
var
  Empty: IFacturearCreateInvoice;
begin
  try
    Api.Invoices.Create(Empty);
    Fail('acepto una factura sin crear');
  except
    on E: EFacturear do
      Contains('NewInvoice', E.Message);
  end;
  try
    Api.Invoices.Get('');
    Fail('acepto un id vacio');
  except
    on E: EFacturear do
      Contains('Falta el id', E.Message);
  end;
end;

procedure UnLoteGrande;
var
  Invoices: array of IFacturearCreateInvoice;
  Batch: TFacturearBatch;
  I: Integer;
begin
  SetLength(Invoices, 500);
  for I := 0 to High(Invoices) do
    Invoices[I] := Simple(I + 1, 'Cuota de ' + AnaNandu);
  Batch := Api.Batches.Wait(Api.Invoices.CreateBatch(Invoices).BatchId, 60000, 10);
  EqualInt(500, Batch.SuccessfulItems);
  Equal('Cuota de ' + AnaNandu, Batch.Items[499].RequestBody['description'].AsString);
end;

var
  Cae: TFacturearCae;  // para medir los strings de la unidad, no los de este programa

begin
  BaseUrl := Env('FACTUREAR_TEST_BASE_URL', 'http://127.0.0.1:8765');
  RawUrl := Env('FACTUREAR_TEST_RAW_URL', 'http://127.0.0.1:8766');
  {$IFDEF FPC}
  if ParamStr(1) = 'utf8' then
  begin
    SetMultiByteConversionCodePage(CP_UTF8);
    SetMultiByteRTLFileSystemCodePage(CP_UTF8);
  end;
  DefaultFormatSettings.DecimalSeparator := ',';
  DefaultFormatSettings.ThousandSeparator := '.';
  {$ELSE}
  {$IFDEF UNICODE}FormatSettings.{$ENDIF}DecimalSeparator := ',';
  {$ENDIF}
  Write('string de ', SizeOf(Cae.Cae[1]) * 8, ' bits, punteros de ', SizeOf(Pointer) * 8, ' bits');
  {$IFDEF FPC}
  Write(', pagina de codigos ', DefaultSystemCodePage);
  {$ENDIF}
  WriteLn;

  Api := Client('test_sk_mock');
  Run('emite y espera el CAE', EmiteYEsperaElCae);
  Run('la misma clave no duplica la factura', LaMismaClaveNoDuplica);
  Run('reintenta un 503, un 429 y un corte sin duplicar', ReintentaSinDuplicar);
  Run('sin reintentos, un corte avisa con la clave usada', UnCorteAvisaConLaClave);
  Run('un rechazo de ARCA trae el motivo', UnRechazoTraeElMotivo);
  Run('si el lote no termina, avisa cual es', SiElLoteNoTerminaAvisa);
  Run('los errores de la API traen codigo y que hacer', LosErroresTraenCodigoYQueHacer);
  Run('lotes: crear, agregar, esperar y reintentar', Lotes);
  Run('listar, PDF, XML, mail y anular', ListarPdfXmlMailYAnular);
  Run('webhooks: administrar', Webhooks);
  Run('manda todos los campos', MandaTodosLosCampos);
  Run('desde otro hilo, sin CoInitialize', DesdeOtroHilo);
  Run('un lote de 500', UnLoteGrande);
  Run('los bytes salen como corresponde', LosBytesSalenComoCorresponde);
  Run('no sigue redirecciones', NoSigueRedirecciones);
  Run('el tiempo maximo incluye el cuerpo', ElTiempoMaximoIncluyeElCuerpo);
  Run('sin servidor, avisa', SinServidorAvisa);
  if Env('FACTUREAR_TEST_TLS_TRUSTED_URL', '') <> '' then
    Run('solo certificados confiables', SoloCertificadosConfiables)
  else
    WriteLn('omito solo certificados confiables: falta FACTUREAR_TEST_TLS_TRUSTED_URL');
  Run('webhooks: verificar la firma', VerificarLaFirma);
  Run('si falla el seguimiento, el error conserva la clave', SiFallaElSeguimientoConservaLaClave);
  Run('una clave de idempotencia invalida no llega a mandarse', UnaClaveInvalidaNoSeManda);
  Run('la API key no aparece en los errores', LaApiKeyNoApareceEnLosErrores);
  Run('respuestas raras', RespuestasRaras);
  Run('cuando se reintenta', CuandoSeReintenta);
  Run('un 409 en curso se reintenta con la misma clave', Un409EnCursoSeReintentaConLaMismaClave);
  Run('motivos de un item con error', MotivosDeUnItem);
  Run('sin CAE queda vacio', SinCaeQuedaVacio);
  Run('numeros con coma decimal', NumerosConComaDecimal);
  Run('leer y escribir JSON', LeerJson);
  Run('caracteres que la pagina de codigos no tiene', CaracteresQueLaPaginaDeCodigosNoTiene);
  Run('rechaza lo que no es JSON', RechazaLoQueNoEsJson);
  Run('faltan datos', FaltanDatos);

  if Failures > 0 then
  begin
    WriteLn(Failures, ' con fallas');
    ExitCode := 1;
  end;
end.
