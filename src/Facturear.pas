{
  SDK de facture.ar para Delphi (7 o mas nuevo) y Lazarus. Facturas electronicas de ARCA.
  Agrega este archivo a tu proyecto: no necesita nada mas. Solo Windows (usa WinHttp).

  - Memoria: no hay nada que liberar. Lo que se crea con New... son interfaces y lo que
    devuelve la API son records.
  - Hilos: cada llamada bloquea hasta que hay respuesta. En un formulario, usalas desde un
    TThread. Un mismo IFacturear sirve para varios hilos y no hace falta CoInitialize.

  https://www.facture.ar/developers - Licencia MIT
}
unit Facturear;

{$IFDEF FPC}
  {$IFNDEF UNICODE}{$MODE DELPHI}{$ENDIF}
{$ENDIF}
{$H+,B-,R-,Q-}

{$IFNDEF MSWINDOWS}
  {$MESSAGE FATAL 'Facturear.pas necesita Windows'}
{$ENDIF}

interface

uses
  Windows, SysUtils;

const
  FACTUREAR_VERSION = '0.1.0';

  // Codigos de ARCA para InvoiceType
  FACTURA_A = 1;
  NOTA_DEBITO_A = 2;
  NOTA_CREDITO_A = 3;
  FACTURA_B = 6;
  NOTA_DEBITO_B = 7;
  NOTA_CREDITO_B = 8;
  FACTURA_C = 11;
  NOTA_DEBITO_C = 12;
  NOTA_CREDITO_C = 13;
  FACTURA_E = 19;
  NOTA_DEBITO_E = 20;
  NOTA_CREDITO_E = 21;

  // Codigos de ARCA para DocTipo
  DOC_CUIT = 80;
  DOC_CUIL = 86;
  DOC_DNI = 96;
  DOC_CONSUMIDOR_FINAL = 99;

  // Codigos de ARCA para AddIva
  IVA_0 = 3;
  IVA_10_5 = 4;
  IVA_21 = 5;
  IVA_27 = 6;
  IVA_5 = 8;
  IVA_2_5 = 9;

  // Eventos de los webhooks
  EVENT_INVOICE_COMPLETED = 'invoice.completed';
  EVENT_INVOICE_FAILED = 'invoice.failed';
  EVENT_BATCH_COMPLETED = 'batch.completed';
  EVENT_DRAFT_REVIEW_REQUIRED = 'draft.review_required';
  EVENT_DFE_MESSAGE_RECEIVED = 'dfe.message.received';
  EVENT_TAX_ACCOUNT_UPDATED = 'tax_account.updated';

  // Valores por defecto de IdempotencyKey. Una clave vacia es un error, nunca "sin clave"
  NEW_KEY = #1'new';  // genera un UUID
  NO_KEY = #1'none';  // no manda clave (solo en Request)

type
  {$IF Declared(TBytes)}
  TFacturearBytes = TBytes;
  {$ELSE}
  TFacturearBytes = array of Byte;
  {$IFEND}
  TFacturearStringArray = array of string;

  TFacturearJsonKind = (jkNull, jkBoolean, jkNumber, jkString, jkArray, jkObject);

  { Un valor JSON. Pedir un campo que no esta devuelve un null, nunca nil, asi que se
    puede encadenar: Factura.Json['cuit']['number'].AsString }
  IFacturearJson = interface
    ['{6D1F0A52-3C0E-4B52-9A53-0F1B7C7E2D01}']
    function Kind: TFacturearJsonKind;
    function Has(const Name: string): Boolean;
    function Get(const Name: string): IFacturearJson;
    { Elementos de la lista o campos del objeto; Index empieza en 0. }
    function Count: Integer;
    function Item(Index: Integer): IFacturearJson;
    function NameOf(Index: Integer): string;
    { El texto, o el valor en JSON si no es un texto. Un null da ''. }
    function AsString: string;
    { Igual que AsString, sin perder los caracteres que la pagina de codigos no tiene. }
    function AsWideString: WideString;
    { 0 si no es un numero. }
    function AsInteger: Int64;
    function AsCurrency: Currency;
    function AsDouble: Double;
    function AsBoolean: Boolean;
    function ToJson: string;
    { Agrega o reemplaza un campo de un objeto. }
    procedure Put(const Name: string; const Value: IFacturearJson);
    { Agrega un elemento a una lista. }
    procedure Add(const Value: IFacturearJson);
    property Fields[const Name: string]: IFacturearJson read Get; default;
  end;

  { Un comprobante. Los campos que no estan aca (feCAEReq, feCabResp, cuit...) estan en Json. }
  TFacturearInvoice = record
    Id: string;
    Environment: string;      // production u homologation
    Status: string;           // success, error o processing
    Amount: Currency;
    VoucherNumber: Int64;
    PtoVta: Integer;
    InvoiceType: Integer;     // FACTURA_A...
    Description: string;
    ErrorMessage: string;
    VoidedBy: string;         // la nota de credito que la anulo (solo en Invoices.List)
    CreatedAt: string;
    UpdatedAt: string;
    Json: IFacturearJson;
  end;
  TFacturearInvoiceArray = array of TFacturearInvoice;

  TFacturearPagination = record
    Page: Integer;
    Limit: Integer;
    TotalCount: Integer;
    TotalPages: Integer;
    HasNextPage: Boolean;
    HasPrevPage: Boolean;
  end;

  TFacturearInvoiceList = record
    Invoices: TFacturearInvoiceArray;
    Pagination: TFacturearPagination;
  end;

  { Filtros de Invoices.List. Los que quedan en '' no se mandan. }
  TFacturearInvoiceFilter = record
    Status: string;           // success, error o processing
    Cuit: string;             // CUIT emisor
    CuitId: string;
    Comprobante: string;      // el numero, sin el punto de venta
    Tipo: string;             // codigo de ARCA: IntToStr(FACTURA_B)
    Receptor: string;         // nombre o documento
    Search: string;
  end;

  { Un pedido aceptado y encolado. ARCA contesta despues: segui el lote con Batches.Wait. }
  TFacturearQueued = record
    Status: string;
    BatchId: string;
    Batch: Boolean;
    Count: Integer;
    Message: string;
    Voids: string;            // la factura que se anula (solo en Invoices.Void)
    IdempotencyKey: string;   // guardala: reenviar con la misma no duplica la factura
    Replayed: Boolean;        // True si es la respuesta guardada de un pedido anterior
    Json: IFacturearJson;
  end;

  TFacturearBatchItem = record
    Id: string;
    Status: string;           // pending, processing, completed o error
    Order: Integer;
    RequestBody: IFacturearJson;
    ResponseBody: IFacturearJson;
    Json: IFacturearJson;
  end;
  TFacturearBatchItemArray = array of TFacturearBatchItem;

  TFacturearBatch = record
    Id: string;
    Status: string;           // pending, processing, completed, completed_with_errors o error
    Environment: string;
    TotalItems: Integer;
    ProcessedItems: Integer;
    SuccessfulItems: Integer;
    FailedItems: Integer;
    CreatedAt: string;
    UpdatedAt: string;
    Items: TFacturearBatchItemArray;
    Json: IFacturearJson;
  end;
  TFacturearBatchArray = array of TFacturearBatch;

  TFacturearBatchList = record
    Batches: TFacturearBatchArray;
    Pagination: TFacturearPagination;
  end;

  TFacturearRetry = record
    Success: Boolean;
    ItemId: string;
    NewStatus: string;
    ManualRetryCount: Integer;
  end;

  TFacturearWebhook = record
    Id: string;
    Url: string;
    Events: TFacturearStringArray;
    IsActive: Boolean;
    Secret: string;           // viene una sola vez, al crearlo: guardalo
    Json: IFacturearJson;
  end;
  TFacturearWebhookArray = array of TFacturearWebhook;

  { Un aviso recibido. Los campos propios de cada evento estan en Json. }
  TFacturearWebhookEvent = record
    Id: string;               // el mismo en cada reintento: usalo para no procesar dos veces
    Event: string;            // EVENT_INVOICE_COMPLETED...
    Environment: string;
    Timestamp: string;
    Json: IFacturearJson;
  end;

  TFacturearCae = record
    Cae: string;              // '' si ARCA no la autorizo
    ExpiresAt: string;        // AAAAMMDD
  end;

  { Base de todos los errores del SDK. }
  EFacturear = class(Exception)
  private
    FIdempotencyKey: string;
  public
    { La clave del pedido, si llevaba una. Reintenta con la misma: con otra saldria una segunda factura. }
    property IdempotencyKey: string read FIdempotencyKey;
  end;

  { La API respondio con un error. Code es estable: usalo para decidir que hacer. }
  EFacturearApi = class(EFacturear)
  private
    FStatus: Integer;
    FCode: string;
    FBody: IFacturearJson;
    function GetResolution: string;
    function GetDetails: IFacturearJson;
  public
    property Status: Integer read FStatus;
    property Code: string read FCode;
    { Que conviene hacer, en palabras de la API. }
    property Resolution: string read GetResolution;
    { Errores de validacion, si los hay. }
    property Details: IFacturearJson read GetDetails;
    property Body: IFacturearJson read FBody;
  end;

  { No hubo respuesta: se corto la conexion o se acabo el tiempo. }
  EFacturearConnection = class(EFacturear)
  private
    FCause: string;
  public
    { El error de Windows. }
    property Cause: string read FCause;
  end;

  { ARCA rechazo la factura, o no paso la validacion. Corregila y mandala con una clave nueva. }
  EFacturearRejected = class(EFacturear)
  private
    FMessages: TFacturearStringArray;
    FBatchId: string;
    FItem: TFacturearBatchItem;
  public
    property Messages: TFacturearStringArray read FMessages;
    property BatchId: string read FBatchId;
    property Item: TFacturearBatchItem read FItem;
  end;

  { El lote no termino en el tiempo pedido. La factura todavia puede salir autorizada: segui
    el lote con Batches.Wait(BatchId) y no la emitas de nuevo con otra clave. }
  EFacturearBatchTimeout = class(EFacturear)
  private
    FBatchId: string;
  public
    property BatchId: string read FBatchId;
  end;

  EFacturearWebhookSignature = class(EFacturear);

  { Datos del cliente del exterior, para la Factura E. }
  IFacturearExport = interface
    ['{6D1F0A52-3C0E-4B52-9A53-0F1B7C7E2D02}']
    procedure SetKind(Value: Integer);
    procedure SetCountry(Value: Integer);
    procedure SetCountryCuit(Value: Int64);
    procedure SetTaxId(const Value: string);
    procedure SetClientAddress(const Value: string);
    procedure SetLanguage(Value: Integer);
    procedure SetPaymentDate(const Value: string);
    procedure SetPaymentTerms(const Value: string);
    procedure SetIncoterms(const Value: string);
    procedure SetIncotermsDetail(const Value: string);
    procedure SetPermit(const Value: string);
    procedure SetPaidInSameCurrency(Value: Boolean);
    procedure SetCommercialNotes(const Value: string);

    { 1 bienes, 2 servicios, 4 otros. }
    property Kind: Integer write SetKind;
    { Codigo de pais de ARCA (212 es Estados Unidos). }
    property Country: Integer write SetCountry;
    { CUIT pais de ARCA. }
    property CountryCuit: Int64 write SetCountryCuit;
    property TaxId: string write SetTaxId;
    property ClientAddress: string write SetClientAddress;
    { 1 castellano, 2 ingles, 3 portugues. }
    property Language: Integer write SetLanguage;
    property PaymentDate: string write SetPaymentDate;
    property PaymentTerms: string write SetPaymentTerms;
    property Incoterms: string write SetIncoterms;
    property IncotermsDetail: string write SetIncotermsDetail;
    { S o N. }
    property Permit: string write SetPermit;
    property PaidInSameCurrency: Boolean write SetPaidInSameCurrency;
    property CommercialNotes: string write SetCommercialNotes;
  end;

  { Una factura para emitir: creala con NewInvoice. Solo ImpTotal es obligatorio, el resto sale
    de la configuracion del CUIT. Se manda lo que asignes, tambien si es 0 o ''. Las fechas son
    AAAAMMDD, ver ArcaDate. Para leer lo asignado, o un campo que el SDK no conoce, usa Json. }
  IFacturearCreateInvoice = interface
    ['{6D1F0A52-3C0E-4B52-9A53-0F1B7C7E2D03}']
    procedure SetImpTotal(Value: Currency);
    procedure SetCuit(const Value: string);
    procedure SetCuitId(const Value: string);
    procedure SetDescription(const Value: string);
    procedure SetDocTipo(Value: Integer);
    procedure SetDocNro(Value: Int64);
    procedure SetCondicionIVAReceptorId(Value: Integer);
    procedure SetClientName(const Value: string);
    procedure SetClientAddress(const Value: string);
    procedure SetCondicionVenta(const Value: string);
    procedure SetInvoiceType(Value: Integer);
    procedure SetPtoVta(Value: Integer);
    procedure SetConcepto(Value: Integer);
    procedure SetCbteFch(const Value: string);
    procedure SetFchServDesde(const Value: string);
    procedure SetFchServHasta(const Value: string);
    procedure SetFchVtoPago(const Value: string);
    procedure SetMonId(const Value: string);
    procedure SetMonCotiz(const Value: Double);
    procedure SetImpNeto(Value: Currency);
    procedure SetImpIVA(Value: Currency);
    procedure SetImpTrib(Value: Currency);
    procedure SetImpTotConc(Value: Currency);
    procedure SetImpOpEx(Value: Currency);
    function GetExport: IFacturearExport;
    function GetJson: IFacturearJson;

    { Manda el PDF a este mail cuando ARCA autoriza. Hasta 5. }
    procedure AddEmailTo(const Address: string);
    { Desglose por alicuota: IVA_21, IVA_10_5... }
    procedure AddIva(Id: Integer; BaseImp, Importe: Currency);
    procedure AddTributo(Id: Integer; const Desc: string; BaseImp: Currency; const Alic: Double; Importe: Currency);
    procedure AddOpcional(const Id, Valor: string);
    procedure AddComprador(DocTipo: Integer; DocNro: Int64; const Porcentaje: Double);
    procedure AddActividad(Id: Integer);
    { Un renglon del comprobante. Discount e IvaRate son porcentajes; en comprobantes C, IvaRate va 0. }
    procedure AddItem(const Description: string; const Quantity, UnitPrice, Discount, IvaRate: Double; Subtotal: Currency);
    { Comprobante asociado: ARCA los exige en notas de credito y debito. Cuit y CbteFch son opcionales. }
    procedure AddCbteAsoc(Tipo, PtoVta: Integer; Nro: Int64; const Cuit: string = ''; const CbteFch: string = '');
    procedure SetPeriodoAsoc(const FchDesde, FchHasta: string);

    { Total, con IVA y tributos incluidos. }
    property ImpTotal: Currency write SetImpTotal;
    { CUIT emisor. Si no se manda, se usa el CUIT por defecto de la cuenta. }
    property Cuit: string write SetCuit;
    property CuitId: string write SetCuitId;
    property Description: string write SetDescription;
    { DOC_CUIT, DOC_DNI... Por defecto, DOC_CONSUMIDOR_FINAL. }
    property DocTipo: Integer write SetDocTipo;
    property DocNro: Int64 write SetDocNro;
    { Del receptor: 1 responsable inscripto, 5 consumidor final, 6 monotributo. }
    property CondicionIVAReceptorId: Integer write SetCondicionIVAReceptorId;
    property ClientName: string write SetClientName;
    property ClientAddress: string write SetClientAddress;
    { contado, cuenta_corriente, tarjeta_debito, tarjeta_credito, transferencia, cheque u otra. }
    property CondicionVenta: string write SetCondicionVenta;
    { FACTURA_A, NOTA_CREDITO_A... }
    property InvoiceType: Integer write SetInvoiceType;
    property PtoVta: Integer write SetPtoVta;
    { 1 productos, 2 servicios, 3 los dos. }
    property Concepto: Integer write SetConcepto;
    property CbteFch: string write SetCbteFch;
    property FchServDesde: string write SetFchServDesde;
    property FchServHasta: string write SetFchServHasta;
    property FchVtoPago: string write SetFchVtoPago;
    { Moneda, codigo de ARCA: PES, DOL, 060 (euro). }
    property MonId: string write SetMonId;
    property MonCotiz: Double write SetMonCotiz;
    property ImpNeto: Currency write SetImpNeto;
    property ImpIVA: Currency write SetImpIVA;
    property ImpTrib: Currency write SetImpTrib;
    property ImpTotConc: Currency write SetImpTotConc;
    property ImpOpEx: Currency write SetImpOpEx;
    { Solo para la Factura E. Usarlo ya lo agrega al pedido. }
    property ExportData: IFacturearExport read GetExport;
    property Json: IFacturearJson read GetJson;
  end;

  { Encabezados: un "nombre: valor" por linea. }
  TFacturearResponse = record
    Status: Integer;
    Headers: string;
    Body: TFacturearBytes;
  end;

  { Quien habla HTTP. Reemplazalo solo para probar tu programa sin red. No tiene que seguir
    redirecciones, y si no hay respuesta tiene que lanzar una excepcion. }
  IFacturearTransport = interface
    ['{6D1F0A52-3C0E-4B52-9A53-0F1B7C7E2D04}']
    function Send(const Method, Url, Headers: string; const Body: TFacturearBytes; TimeoutMs: Integer): TFacturearResponse;
  end;

  IFacturearInvoices = interface
    ['{6D1F0A52-3C0E-4B52-9A53-0F1B7C7E2D05}']
    { Encola una factura. Responde enseguida, antes que ARCA: el resultado llega al lote o por webhook. }
    function Create(const Invoice: IFacturearCreateInvoice; const IdempotencyKey: string = NEW_KEY): TFacturearQueued;
    { Encola de 1 a 500 facturas en un lote. La clave vale para el lote entero. }
    function CreateBatch(const Invoices: array of IFacturearCreateInvoice; const IdempotencyKey: string = NEW_KEY): TFacturearQueued;
    { Emite una factura y espera a ARCA. Devuelve la factura autorizada, o lanza EFacturearRejected
      si la rechazo y EFacturearBatchTimeout si tarda mas de WaitMs. }
    function CreateAndWait(const Invoice: IFacturearCreateInvoice; const IdempotencyKey: string = NEW_KEY;
      WaitMs: Integer = 60000; PollMs: Integer = 1000): TFacturearInvoice;
    { Limit va de 1 a 100. }
    function List(Page: Integer = 1; Limit: Integer = 10): TFacturearInvoiceList; overload;
    function List(const Filter: TFacturearInvoiceFilter; Page: Integer = 1; Limit: Integer = 10): TFacturearInvoiceList; overload;
    function Get(const Id: string): TFacturearInvoice;
    { El PDF del comprobante. Para guardarlo, ver SaveBytes. }
    function Pdf(const Id: string): TFacturearBytes;
    { La respuesta de ARCA en XML. }
    function Xml(const Id: string): string;
    { Manda el PDF por mail, a entre 1 y 5 direcciones. Devuelve a quienes. }
    function Email(const Id: string; const Addresses: array of string; const Text: string = ''): TFacturearStringArray;
    { Anula la factura entera con una nota de credito. En produccion no se puede deshacer. }
    function Void(const Id: string; const IdempotencyKey: string = NEW_KEY): TFacturearQueued;
    { Anula la factura y espera la nota de credito autorizada. }
    function VoidAndWait(const Id: string; const IdempotencyKey: string = NEW_KEY;
      WaitMs: Integer = 60000; PollMs: Integer = 1000): TFacturearInvoice;
  end;

  IFacturearBatches = interface
    ['{6D1F0A52-3C0E-4B52-9A53-0F1B7C7E2D06}']
    function Get(const Id: string): TFacturearBatch;
    function List(Page: Integer = 1; Limit: Integer = 10): TFacturearBatchList;
    { Agrega facturas a un lote que todavia no termino. }
    function Add(const Id: string; const Invoices: array of IFacturearCreateInvoice; const IdempotencyKey: string = NEW_KEY): TFacturearQueued;
    { Vuelve a encolar un item en error, con los mismos datos. Hasta 5 veces por item. }
    function RetryItem(const BatchId, ItemId: string): TFacturearRetry;
    { Espera a que el lote termine, con o sin errores. }
    function Wait(const Id: string; WaitMs: Integer = 60000; PollMs: Integer = 1000): TFacturearBatch;
  end;

  IFacturearWebhooks = interface
    ['{6D1F0A52-3C0E-4B52-9A53-0F1B7C7E2D07}']
    function List: TFacturearWebhookArray;
    { Necesita una clave de produccion. Secret viene una sola vez: guardalo. Headers es un JsonObject
      con los encabezados que quieras recibir en cada aviso. }
    function Create(const Url: string; const Events: array of string; const Headers: IFacturearJson = nil): TFacturearWebhook;
    { Cambia solo los campos que mandes: url, events, headers (JsonNull los borra) o
      isActive. Es un JsonObject. }
    function Update(const Id: string; const Changes: IFacturearJson): TFacturearWebhook;
    function Delete(const Id: string): Boolean;
  end;

  { Cliente de la API de facture.ar. Crealo con NewFacturear. }
  IFacturear = interface
    ['{6D1F0A52-3C0E-4B52-9A53-0F1B7C7E2D08}']
    function Invoices: IFacturearInvoices;
    function Batches: IFacturearBatches;
    function Webhooks: IFacturearWebhooks;
    { Un pedido a la API, con reintentos. Sirve para operaciones que el SDK todavia no cubre. Un POST
      sin clave no se reintenta ante un corte o un 5xx. La respuesta se lee con ParseJson(Body). }
    function Request(const Method, Path: string; const Body: IFacturearJson = nil;
      const IdempotencyKey: string = NO_KEY; const Accept: string = 'application/json'): TFacturearResponse;
  end;

{ La clave define el entorno: test_sk_ prueba, prod_sk_ emite de verdad. Si ApiKey es '', se usa la
  variable de entorno FACTUREAR_API_KEY. TimeoutMs vale para cada etapa de un pedido: conectar,
  mandar y recibir. MaxRetries son los reintentos ante cortes, 5xx y 429. }
function NewFacturear(const ApiKey: string = ''; const BaseUrl: string = 'https://www.facture.ar';
  TimeoutMs: Integer = 30000; MaxRetries: Integer = 3; const Transport: IFacturearTransport = nil): IFacturear;

function NewInvoice: IFacturearCreateInvoice;

{ Un UUID. Guardalo antes de emitir y, si el programa se cae, repeti el pedido con el mismo. }
function NewIdempotencyKey: string;

{ El CAE y su vencimiento. Quedan en '' si ARCA no la autorizo. }
function CaeOf(const Invoice: TFacturearInvoice): TFacturearCae;

{ Por que fallo un item de un lote. }
function ErrorMessagesOf(const Item: TFacturearBatchItem): TFacturearStringArray;

{ Verifica el header Facturear-Signature y devuelve el aviso, o lanza EFacturearWebhookSignature.
  RawBody es el cuerpo tal como llego, sin convertir. En Delphi 7 a 2007 un string sirve si tiene
  esos mismos bytes (Request.Content). ToleranceSeconds es la antiguedad maxima; 0 la ignora.
  NowUnix es la hora actual, para pruebas. }
function VerifyWebhook(const RawBody: TFacturearBytes; const Signature, Secret: string;
  ToleranceSeconds: Integer = 300; NowUnix: Int64 = 0): TFacturearWebhookEvent; overload;
function VerifyWebhook(const RawBody, Signature, Secret: string;
  ToleranceSeconds: Integer = 300; NowUnix: Int64 = 0): TFacturearWebhookEvent; overload;

{ Una fecha como la pide ARCA: AAAAMMDD. }
function ArcaDate(Value: TDateTime): string;

{ Guarda un PDF en un archivo. }
procedure SaveBytes(const Bytes: TFacturearBytes; const FileName: string);

{ Lanza EFacturear si no es JSON. }
function ParseJson(const Text: string): IFacturearJson; overload;
function ParseJson(const Utf8: TFacturearBytes): IFacturearJson; overload;
function JsonObject: IFacturearJson;
function JsonArray: IFacturearJson;
function JsonNull: IFacturearJson;
function JsonText(const Value: string): IFacturearJson;
function JsonInteger(Value: Int64): IFacturearJson;
function JsonMoney(Value: Currency): IFacturearJson;
function JsonNumber(const Value: Double): IFacturearJson;
function JsonBoolean(Value: Boolean): IFacturearJson;

{ El valor de un encabezado de la respuesta, o '' si no esta. }
function HeaderValue(const Response: TFacturearResponse; const Name: string): string;

implementation

uses
  Classes, Variants, ActiveX, ComObj;

const
  MaxWaitMs = 60000;
  MaxJsonDepth = 100;

var
  // Punto decimal siempre: en Argentina el separador de Windows es la coma
  JsonFormat: TFormatSettings;

{ ---- Texto ---- }

{ Un caracter que la pagina de codigos no tiene queda como un solo "?", aunque en UTF-16 sean dos. }
function WideToStr(const Value: WideString): string;
var
  Text: WideString;
  I: Integer;
begin
  Text := Value;
  I := 1;
  while I < Length(Text) do
  begin
    if (Text[I] >= WideChar($D800)) and (Text[I] <= WideChar($DBFF)) and (string(Copy(Text, I, 2)) = '??') then
    begin
      Text[I] := '?';
      Delete(Text, I + 1, 1);
    end;
    Inc(I);
  end;
  Result := string(Text);
end;

function WideToUtf8(const Value: WideString): TFacturearBytes;
var
  Size: Integer;
begin
  Result := nil;
  if Value = '' then
    Exit;
  Size := WideCharToMultiByte(CP_UTF8, 0, PWideChar(Value), Length(Value), nil, 0, nil, nil);
  SetLength(Result, Size);
  WideCharToMultiByte(CP_UTF8, 0, PWideChar(Value), Length(Value), PAnsiChar(Pointer(Result)), Size, nil, nil);
end;

function Utf8ToWide(const Bytes: TFacturearBytes): WideString;
var
  Size: Integer;
begin
  Result := '';
  if Length(Bytes) = 0 then
    Exit;
  Size := MultiByteToWideChar(CP_UTF8, 0, PAnsiChar(Pointer(Bytes)), Length(Bytes), nil, 0);
  SetLength(Result, Size);
  MultiByteToWideChar(CP_UTF8, 0, PAnsiChar(Pointer(Bytes)), Length(Bytes), PWideChar(Result), Size);
  if Result[1] = WideChar($FEFF) then
    Delete(Result, 1, 1);
end;

function IsPrintableAscii(const Value: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to Length(Value) do
    if (Value[I] < ' ') or (Value[I] > '~') then
      Exit;
  Result := True;
end;

{ Para un valor dentro de la ruta o de la consulta. }
function UrlEncode(const Value: string): string;
var
  Bytes: TFacturearBytes;
  I: Integer;
begin
  Result := '';
  Bytes := WideToUtf8(WideString(Value));
  for I := 0 to Length(Bytes) - 1 do
    case Bytes[I] of
      Ord('A')..Ord('Z'), Ord('a')..Ord('z'), Ord('0')..Ord('9'), Ord('-'), Ord('_'), Ord('.'), Ord('~'):
        Result := Result + Chr(Bytes[I]);
    else
      Result := Result + '%' + IntToHex(Bytes[I], 2);
    end;
end;

function ArcaDate(Value: TDateTime): string;
begin
  Result := FormatDateTime('yyyymmdd', Value);
end;

procedure SaveBytes(const Bytes: TFacturearBytes; const FileName: string);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(FileName, fmCreate);
  try
    if Length(Bytes) > 0 then
      Stream.WriteBuffer(Bytes[0], Length(Bytes));
  finally
    Stream.Free;
  end;
end;

{ ---- JSON ---- }

type
  TJson = class(TInterfacedObject, IFacturearJson)
  private
    FKind: TFacturearJsonKind;
    FText: WideString;  // el texto, o el numero y el booleano como van en JSON
    FNames: TFacturearStringArray;
    FItems: array of IFacturearJson;
    procedure Append(const Name: string; const Value: IFacturearJson);
    function IndexOf(const Name: string): Integer;
  public
    constructor New(Kind: TFacturearJsonKind; const Text: WideString = '');
    function Kind: TFacturearJsonKind;
    function Has(const Name: string): Boolean;
    function Get(const Name: string): IFacturearJson;
    function Count: Integer;
    function Item(Index: Integer): IFacturearJson;
    function NameOf(Index: Integer): string;
    function AsString: string;
    function AsWideString: WideString;
    function AsInteger: Int64;
    function AsCurrency: Currency;
    function AsDouble: Double;
    function AsBoolean: Boolean;
    function ToJson: string;
    procedure Put(const Name: string; const Value: IFacturearJson);
    procedure Add(const Value: IFacturearJson);
  end;

function IsDigit(C: WideChar): Boolean;
begin
  Result := (C >= '0') and (C <= '9');
end;

{ nil si no es JSON valido. }
function TryParseJson(const S: WideString): IFacturearJson;
var
  P: Integer;

  function Current: WideChar;
  begin
    if P <= Length(S) then
      Result := S[P]
    else
      Result := #0;
  end;

  procedure SkipBlanks;
  begin
    while (Current = ' ') or (Current = #9) or (Current = #10) or (Current = #13) do
      Inc(P);
  end;

  function SkipDigits: Boolean;
  begin
    Result := IsDigit(Current);
    while IsDigit(Current) do
      Inc(P);
  end;

  function ParseNumber(out Value: WideString): Boolean;
  var
    Start: Integer;
  begin
    Result := False;
    Start := P;
    if Current = '-' then
      Inc(P);
    if Current = '0' then
      Inc(P)
    else if not SkipDigits then
      Exit;
    if Current = '.' then
    begin
      Inc(P);
      if not SkipDigits then
        Exit;
    end;
    if (Current = 'e') or (Current = 'E') then
    begin
      Inc(P);
      if (Current = '+') or (Current = '-') then
        Inc(P);
      if not SkipDigits then
        Exit;
    end;
    Value := Copy(S, Start, P - Start);
    Result := True;
  end;

  function ParseHex(out Value: WideChar): Boolean;
  var
    I, Code: Integer;
    C: WideChar;
  begin
    Result := False;
    Code := 0;
    for I := 1 to 4 do
    begin
      C := Current;
      if IsDigit(C) then
        Code := Code * 16 + Ord(C) - Ord('0')
      else if (C >= 'a') and (C <= 'f') then
        Code := Code * 16 + Ord(C) - Ord('a') + 10
      else if (C >= 'A') and (C <= 'F') then
        Code := Code * 16 + Ord(C) - Ord('A') + 10
      else
        Exit;
      Inc(P);
    end;
    Value := WideChar(Code);
    Result := True;
  end;

  function ParseText(out Value: WideString): Boolean;
  var
    Start: Integer;
    C: WideChar;
  begin
    Result := False;
    Value := '';
    if Current <> '"' then
      Exit;
    Inc(P);
    Start := P;
    while (P <= Length(S)) and (S[P] >= ' ') do
    begin
      C := S[P];
      Inc(P);
      if C = '"' then
      begin
        Value := Value + Copy(S, Start, P - Start - 1);
        Result := True;
        Exit;
      end;
      if C = '\' then
      begin
        Value := Value + Copy(S, Start, P - Start - 1);
        C := Current;
        Inc(P);
        case Ord(C) of
          Ord('"'), Ord('\'), Ord('/'): ;
          Ord('b'): C := #8;
          Ord('f'): C := #12;
          Ord('n'): C := #10;
          Ord('r'): C := #13;
          Ord('t'): C := #9;
          Ord('u'):
            if not ParseHex(C) then
              Exit;
        else
          Exit;
        end;
        Value := Value + C;
        Start := P;
      end;
    end;
  end;

  function ParseValue(Depth: Integer): IFacturearJson;
  var
    Node: TJson;
    Child: IFacturearJson;
    Text: WideString;
    Close: WideChar;
  begin
    Result := nil;
    SkipBlanks;
    if Depth > MaxJsonDepth then
      Exit;
    if (Current = '{') or (Current = '[') then
    begin
      if Current = '{' then
      begin
        Node := TJson.New(jkObject);
        Close := '}';
      end
      else
      begin
        Node := TJson.New(jkArray);
        Close := ']';
      end;
      Result := Node;
      Inc(P);
      SkipBlanks;
      if Current <> Close then
        repeat
          Text := '';
          SkipBlanks;
          if Node.FKind = jkObject then
          begin
            Child := nil;
            if ParseText(Text) then
            begin
              SkipBlanks;
              if Current = ':' then
              begin
                Inc(P);
                Child := ParseValue(Depth + 1);
              end;
            end;
          end
          else
            Child := ParseValue(Depth + 1);
          if Child = nil then
          begin
            Result := nil;
            Exit;
          end;
          Node.Append(WideToStr(Text), Child);
          SkipBlanks;
          if Current <> ',' then
            Break;
          Inc(P);
        until False;
      if Current = Close then
        Inc(P)
      else
        Result := nil;
    end
    else if Current = '"' then
    begin
      if ParseText(Text) then
        Result := TJson.New(jkString, Text);
    end
    else if Copy(S, P, 4) = 'true' then
    begin
      Inc(P, 4);
      Result := JsonBoolean(True);
    end
    else if Copy(S, P, 5) = 'false' then
    begin
      Inc(P, 5);
      Result := JsonBoolean(False);
    end
    else if Copy(S, P, 4) = 'null' then
    begin
      Inc(P, 4);
      Result := JsonNull;
    end
    else if ParseNumber(Text) then
      Result := TJson.New(jkNumber, Text);
  end;

begin
  P := 1;
  Result := ParseValue(1);
  SkipBlanks;
  if P <= Length(S) then
    Result := nil;
end;

{ Los mensajes con acentos se escriben con \u00e1: asi este archivo es ASCII y salen bien en
  cualquier compilador y pagina de codigos. }
function Msg(const Text: string): string;
begin
  Result := TryParseJson('"' + Text + '"').AsString;
end;

function JsonToWide(const Json: IFacturearJson): WideString;
var
  Buffer: WideString;
  Size: Integer;

  procedure Write(const Text: WideString);
  begin
    if Text = '' then
      Exit;
    if Size + Length(Text) > Length(Buffer) then
      SetLength(Buffer, (Size + Length(Text)) * 2);
    Move(Text[1], Buffer[Size + 1], Length(Text) * SizeOf(WideChar));
    Inc(Size, Length(Text));
  end;

  procedure WriteText(const Text: WideString);
  var
    I, Start: Integer;
  begin
    Write('"');
    Start := 1;
    for I := 1 to Length(Text) do
      if (Text[I] < ' ') or (Text[I] = '"') or (Text[I] = '\') then
      begin
        Write(Copy(Text, Start, I - Start));
        if Text[I] < ' ' then
          Write('\u' + WideString(IntToHex(Ord(Text[I]), 4)))
        else
          Write('\' + Copy(Text, I, 1));
        Start := I + 1;
      end;
    Write(Copy(Text, Start, Length(Text)));
    Write('"');
  end;

  procedure WriteValue(const Value: IFacturearJson);
  var
    I: Integer;
  begin
    case Value.Kind of
      jkNull:
        Write('null');
      jkString:
        WriteText(Value.AsWideString);
      jkArray, jkObject:
        begin
          if Value.Kind = jkArray then
            Write('[')
          else
            Write('{');
          for I := 0 to Value.Count - 1 do
          begin
            if I > 0 then
              Write(',');
            if Value.Kind = jkObject then
            begin
              WriteText(WideString(Value.NameOf(I)));
              Write(':');
            end;
            WriteValue(Value.Item(I));
          end;
          if Value.Kind = jkArray then
            Write(']')
          else
            Write('}');
        end;
    else
      Write(Value.AsWideString);
    end;
  end;

begin
  Buffer := '';
  Size := 0;
  WriteValue(Json);
  Result := Copy(Buffer, 1, Size);
end;

constructor TJson.New(Kind: TFacturearJsonKind; const Text: WideString = '');
begin
  inherited Create;
  FKind := Kind;
  FText := Text;
end;

function TJson.Kind: TFacturearJsonKind;
begin
  Result := FKind;
end;

procedure TJson.Append(const Name: string; const Value: IFacturearJson);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[Length(FItems) - 1] := Value;
  if FKind = jkObject then
  begin
    SetLength(FNames, Length(FItems));
    FNames[Length(FItems) - 1] := Name;
  end;
end;

{ Desde el final: si un campo viene repetido, vale el ultimo. }
function TJson.IndexOf(const Name: string): Integer;
begin
  Result := Length(FNames) - 1;
  while (Result >= 0) and (FNames[Result] <> Name) do
    Dec(Result);
end;

function TJson.Has(const Name: string): Boolean;
begin
  Result := IndexOf(Name) >= 0;
end;

function TJson.Get(const Name: string): IFacturearJson;
var
  Index: Integer;
begin
  Index := IndexOf(Name);
  if Index >= 0 then
    Result := FItems[Index]
  else
    Result := JsonNull;
end;

function TJson.Count: Integer;
begin
  Result := Length(FItems);
end;

function TJson.Item(Index: Integer): IFacturearJson;
begin
  if (Index < 0) or (Index >= Length(FItems)) then
    raise EFacturear.Create(Msg('El JSON no tiene un elemento en esa posici\u00f3n'));
  Result := FItems[Index];
end;

function TJson.NameOf(Index: Integer): string;
begin
  if (Index < 0) or (Index >= Length(FNames)) then
    raise EFacturear.Create(Msg('El JSON no tiene un campo en esa posici\u00f3n'));
  Result := FNames[Index];
end;

function TJson.AsWideString: WideString;
begin
  if FKind in [jkArray, jkObject] then
    Result := JsonToWide(Self)
  else
    Result := FText;
end;

function TJson.AsString: string;
begin
  Result := WideToStr(AsWideString);
end;

function TJson.AsDouble: Double;
var
  Code: Integer;
begin
  Result := 0;
  if FKind <> jkNumber then
    Exit;
  Val(string(FText), Result, Code);
  if Code <> 0 then
    Result := 0;
end;

function TJson.AsInteger: Int64;
var
  Value: Double;
begin
  Result := 0;
  if FKind <> jkNumber then
    Exit;
  Value := AsDouble;
  if Abs(Value) < 9.2E18 then
    Result := StrToInt64Def(string(FText), Trunc(Value));
end;

{ Sin pasar por Double, que no alcanza para los importes mas grandes que acepta ARCA. }
function TJson.AsCurrency: Currency;
var
  Whole, Decimals: string;
  Dot: Integer;
  Scaled: Int64;
begin
  Result := 0;
  if (FKind <> jkNumber) or (Abs(AsDouble) > 9.2E14) then
    Exit;
  Whole := string(FText);
  if Pos('E', UpperCase(Whole)) > 0 then
  begin
    Result := AsDouble;
    Exit;
  end;
  Decimals := '';
  Dot := Pos('.', Whole);
  if Dot > 0 then
  begin
    Decimals := Copy(Whole, Dot + 1, Length(Whole));
    Whole := Copy(Whole, 1, Dot - 1);
  end;
  Decimals := Decimals + '00000';
  // Un Currency es un Int64 con cuatro decimales
  Scaled := StrToInt64(Whole + Copy(Decimals, 1, 4));
  if Decimals[5] >= '5' then
    if Whole[1] = '-' then
      Dec(Scaled)
    else
      Inc(Scaled);
  PInt64(@Result)^ := Scaled;
end;

function TJson.AsBoolean: Boolean;
begin
  Result := (FKind = jkBoolean) and (FText = 'true');
end;

function TJson.ToJson: string;
begin
  Result := WideToStr(JsonToWide(Self));
end;

procedure TJson.Put(const Name: string; const Value: IFacturearJson);
var
  Index: Integer;
begin
  if FKind <> jkObject then
    raise EFacturear.Create('Put necesita un objeto JSON');
  Index := IndexOf(Name);
  if Index >= 0 then
    FItems[Index] := Value
  else
    Append(Name, Value);
end;

procedure TJson.Add(const Value: IFacturearJson);
begin
  if FKind <> jkArray then
    raise EFacturear.Create('Add necesita una lista JSON');
  Append('', Value);
end;

function ParseJson(const Text: string): IFacturearJson;
begin
  Result := TryParseJson(WideString(Text));
  if Result = nil then
    raise EFacturear.Create('El texto no es JSON');
end;

function ParseJson(const Utf8: TFacturearBytes): IFacturearJson;
begin
  Result := TryParseJson(Utf8ToWide(Utf8));
  if Result = nil then
    raise EFacturear.Create('El texto no es JSON');
end;

function JsonObject: IFacturearJson;
begin
  Result := TJson.New(jkObject);
end;

function JsonArray: IFacturearJson;
begin
  Result := TJson.New(jkArray);
end;

function JsonNull: IFacturearJson;
begin
  Result := TJson.New(jkNull);
end;

function JsonText(const Value: string): IFacturearJson;
begin
  Result := TJson.New(jkString, WideString(Value));
end;

function JsonInteger(Value: Int64): IFacturearJson;
begin
  Result := TJson.New(jkNumber, WideString(IntToStr(Value)));
end;

function JsonMoney(Value: Currency): IFacturearJson;
var
  Scaled: Int64;
  Text: string;
begin
  // Un Currency es un Int64 con cuatro decimales: asi no pasa por coma flotante
  Scaled := PInt64(@Value)^;
  Text := IntToStr(Abs(Scaled) div 10000);
  if Scaled mod 10000 <> 0 then
  begin
    Text := Text + '.' + Copy(IntToStr(10000 + Abs(Scaled) mod 10000), 2, 4);
    while Text[Length(Text)] = '0' do
      SetLength(Text, Length(Text) - 1);
  end;
  if Scaled < 0 then
    Text := '-' + Text;
  Result := TJson.New(jkNumber, WideString(Text));
end;

function JsonNumber(const Value: Double): IFacturearJson;
var
  Text: string;
begin
  // Quince cifras: las que un Double guarda exactas. Asi 0.1 + 0.2 sale 0.3
  Text := FloatToStrF(Value, ffGeneral, 15, 0, JsonFormat);
  if (Text = '') or (Text[Length(Text)] < '0') or (Text[Length(Text)] > '9') then
    raise EFacturear.Create(Msg('Un n\u00famero infinito o indefinido no se puede mandar'));
  Result := TJson.New(jkNumber, WideString(Text));
end;

function JsonBoolean(Value: Boolean): IFacturearJson;
begin
  if Value then
    Result := TJson.New(jkBoolean, 'true')
  else
    Result := TJson.New(jkBoolean, 'false');
end;

{ ---- La factura para emitir ---- }

type
  TExport = class(TInterfacedObject, IFacturearExport)
  private
    FJson: IFacturearJson;
  public
    constructor New(const Json: IFacturearJson);
    procedure SetKind(Value: Integer);
    procedure SetCountry(Value: Integer);
    procedure SetCountryCuit(Value: Int64);
    procedure SetTaxId(const Value: string);
    procedure SetClientAddress(const Value: string);
    procedure SetLanguage(Value: Integer);
    procedure SetPaymentDate(const Value: string);
    procedure SetPaymentTerms(const Value: string);
    procedure SetIncoterms(const Value: string);
    procedure SetIncotermsDetail(const Value: string);
    procedure SetPermit(const Value: string);
    procedure SetPaidInSameCurrency(Value: Boolean);
    procedure SetCommercialNotes(const Value: string);
  end;

  TCreateInvoice = class(TInterfacedObject, IFacturearCreateInvoice)
  private
    FJson: IFacturearJson;
    FExport: IFacturearExport;
    procedure AddTo(const Field: string; const Value: IFacturearJson);
  public
    constructor New;
    procedure SetImpTotal(Value: Currency);
    procedure SetCuit(const Value: string);
    procedure SetCuitId(const Value: string);
    procedure SetDescription(const Value: string);
    procedure SetDocTipo(Value: Integer);
    procedure SetDocNro(Value: Int64);
    procedure SetCondicionIVAReceptorId(Value: Integer);
    procedure SetClientName(const Value: string);
    procedure SetClientAddress(const Value: string);
    procedure SetCondicionVenta(const Value: string);
    procedure SetInvoiceType(Value: Integer);
    procedure SetPtoVta(Value: Integer);
    procedure SetConcepto(Value: Integer);
    procedure SetCbteFch(const Value: string);
    procedure SetFchServDesde(const Value: string);
    procedure SetFchServHasta(const Value: string);
    procedure SetFchVtoPago(const Value: string);
    procedure SetMonId(const Value: string);
    procedure SetMonCotiz(const Value: Double);
    procedure SetImpNeto(Value: Currency);
    procedure SetImpIVA(Value: Currency);
    procedure SetImpTrib(Value: Currency);
    procedure SetImpTotConc(Value: Currency);
    procedure SetImpOpEx(Value: Currency);
    function GetExport: IFacturearExport;
    function GetJson: IFacturearJson;
    procedure AddEmailTo(const Address: string);
    procedure AddIva(Id: Integer; BaseImp, Importe: Currency);
    procedure AddTributo(Id: Integer; const Desc: string; BaseImp: Currency; const Alic: Double; Importe: Currency);
    procedure AddOpcional(const Id, Valor: string);
    procedure AddComprador(DocTipo: Integer; DocNro: Int64; const Porcentaje: Double);
    procedure AddActividad(Id: Integer);
    procedure AddItem(const Description: string; const Quantity, UnitPrice, Discount, IvaRate: Double; Subtotal: Currency);
    procedure AddCbteAsoc(Tipo, PtoVta: Integer; Nro: Int64; const Cuit: string = ''; const CbteFch: string = '');
    procedure SetPeriodoAsoc(const FchDesde, FchHasta: string);
  end;

constructor TExport.New(const Json: IFacturearJson);
begin
  inherited Create;
  FJson := Json;
end;

procedure TExport.SetKind(Value: Integer);
begin
  FJson.Put('kind', JsonInteger(Value));
end;

procedure TExport.SetCountry(Value: Integer);
begin
  FJson.Put('country', JsonInteger(Value));
end;

procedure TExport.SetCountryCuit(Value: Int64);
begin
  FJson.Put('countryCuit', JsonInteger(Value));
end;

procedure TExport.SetTaxId(const Value: string);
begin
  FJson.Put('taxId', JsonText(Value));
end;

procedure TExport.SetClientAddress(const Value: string);
begin
  FJson.Put('clientAddress', JsonText(Value));
end;

procedure TExport.SetLanguage(Value: Integer);
begin
  FJson.Put('language', JsonInteger(Value));
end;

procedure TExport.SetPaymentDate(const Value: string);
begin
  FJson.Put('paymentDate', JsonText(Value));
end;

procedure TExport.SetPaymentTerms(const Value: string);
begin
  FJson.Put('paymentTerms', JsonText(Value));
end;

procedure TExport.SetIncoterms(const Value: string);
begin
  FJson.Put('incoterms', JsonText(Value));
end;

procedure TExport.SetIncotermsDetail(const Value: string);
begin
  FJson.Put('incotermsDetail', JsonText(Value));
end;

procedure TExport.SetPermit(const Value: string);
begin
  FJson.Put('permit', JsonText(Value));
end;

procedure TExport.SetPaidInSameCurrency(Value: Boolean);
begin
  FJson.Put('paidInSameCurrency', JsonBoolean(Value));
end;

procedure TExport.SetCommercialNotes(const Value: string);
begin
  FJson.Put('commercialNotes', JsonText(Value));
end;

constructor TCreateInvoice.New;
begin
  inherited Create;
  FJson := JsonObject;
end;

procedure TCreateInvoice.SetImpTotal(Value: Currency);
begin
  FJson.Put('impTotal', JsonMoney(Value));
end;

procedure TCreateInvoice.SetCuit(const Value: string);
begin
  FJson.Put('cuit', JsonText(Value));
end;

procedure TCreateInvoice.SetCuitId(const Value: string);
begin
  FJson.Put('cuitId', JsonText(Value));
end;

procedure TCreateInvoice.SetDescription(const Value: string);
begin
  FJson.Put('description', JsonText(Value));
end;

procedure TCreateInvoice.SetDocTipo(Value: Integer);
begin
  FJson.Put('docTipo', JsonInteger(Value));
end;

procedure TCreateInvoice.SetDocNro(Value: Int64);
begin
  FJson.Put('docNro', JsonInteger(Value));
end;

procedure TCreateInvoice.SetCondicionIVAReceptorId(Value: Integer);
begin
  FJson.Put('condicionIVAReceptorId', JsonInteger(Value));
end;

procedure TCreateInvoice.SetClientName(const Value: string);
begin
  FJson.Put('clientName', JsonText(Value));
end;

procedure TCreateInvoice.SetClientAddress(const Value: string);
begin
  FJson.Put('clientAddress', JsonText(Value));
end;

procedure TCreateInvoice.SetCondicionVenta(const Value: string);
begin
  FJson.Put('condicionVenta', JsonText(Value));
end;

procedure TCreateInvoice.SetInvoiceType(Value: Integer);
begin
  FJson.Put('invoiceType', JsonInteger(Value));
end;

procedure TCreateInvoice.SetPtoVta(Value: Integer);
begin
  FJson.Put('ptoVta', JsonInteger(Value));
end;

procedure TCreateInvoice.SetConcepto(Value: Integer);
begin
  FJson.Put('concepto', JsonInteger(Value));
end;

procedure TCreateInvoice.SetCbteFch(const Value: string);
begin
  FJson.Put('cbteFch', JsonText(Value));
end;

procedure TCreateInvoice.SetFchServDesde(const Value: string);
begin
  FJson.Put('fchServDesde', JsonText(Value));
end;

procedure TCreateInvoice.SetFchServHasta(const Value: string);
begin
  FJson.Put('fchServHasta', JsonText(Value));
end;

procedure TCreateInvoice.SetFchVtoPago(const Value: string);
begin
  FJson.Put('fchVtoPago', JsonText(Value));
end;

procedure TCreateInvoice.SetMonId(const Value: string);
begin
  FJson.Put('monId', JsonText(Value));
end;

procedure TCreateInvoice.SetMonCotiz(const Value: Double);
begin
  FJson.Put('monCotiz', JsonNumber(Value));
end;

procedure TCreateInvoice.SetImpNeto(Value: Currency);
begin
  FJson.Put('impNeto', JsonMoney(Value));
end;

procedure TCreateInvoice.SetImpIVA(Value: Currency);
begin
  FJson.Put('impIVA', JsonMoney(Value));
end;

procedure TCreateInvoice.SetImpTrib(Value: Currency);
begin
  FJson.Put('impTrib', JsonMoney(Value));
end;

procedure TCreateInvoice.SetImpTotConc(Value: Currency);
begin
  FJson.Put('impTotConc', JsonMoney(Value));
end;

procedure TCreateInvoice.SetImpOpEx(Value: Currency);
begin
  FJson.Put('impOpEx', JsonMoney(Value));
end;

function TCreateInvoice.GetExport: IFacturearExport;
begin
  if FExport = nil then
  begin
    FJson.Put('export', JsonObject);
    FExport := TExport.New(FJson['export']);
  end;
  Result := FExport;
end;

function TCreateInvoice.GetJson: IFacturearJson;
begin
  Result := FJson;
end;

procedure TCreateInvoice.AddTo(const Field: string; const Value: IFacturearJson);
begin
  if not FJson.Has(Field) then
    FJson.Put(Field, JsonArray);
  FJson[Field].Add(Value);
end;

procedure TCreateInvoice.AddEmailTo(const Address: string);
begin
  AddTo('emailTo', JsonText(Address));
end;

procedure TCreateInvoice.AddIva(Id: Integer; BaseImp, Importe: Currency);
var
  Row: IFacturearJson;
begin
  Row := JsonObject;
  Row.Put('id', JsonInteger(Id));
  Row.Put('baseImp', JsonMoney(BaseImp));
  Row.Put('importe', JsonMoney(Importe));
  AddTo('iva', Row);
end;

procedure TCreateInvoice.AddTributo(Id: Integer; const Desc: string; BaseImp: Currency; const Alic: Double; Importe: Currency);
var
  Row: IFacturearJson;
begin
  Row := JsonObject;
  Row.Put('id', JsonInteger(Id));
  Row.Put('desc', JsonText(Desc));
  Row.Put('baseImp', JsonMoney(BaseImp));
  Row.Put('alic', JsonNumber(Alic));
  Row.Put('importe', JsonMoney(Importe));
  AddTo('tributos', Row);
end;

procedure TCreateInvoice.AddOpcional(const Id, Valor: string);
var
  Row: IFacturearJson;
begin
  Row := JsonObject;
  Row.Put('id', JsonText(Id));
  Row.Put('valor', JsonText(Valor));
  AddTo('opcionales', Row);
end;

procedure TCreateInvoice.AddComprador(DocTipo: Integer; DocNro: Int64; const Porcentaje: Double);
var
  Row: IFacturearJson;
begin
  Row := JsonObject;
  Row.Put('docTipo', JsonInteger(DocTipo));
  Row.Put('docNro', JsonInteger(DocNro));
  Row.Put('porcentaje', JsonNumber(Porcentaje));
  AddTo('compradores', Row);
end;

procedure TCreateInvoice.AddActividad(Id: Integer);
var
  Row: IFacturearJson;
begin
  Row := JsonObject;
  Row.Put('id', JsonInteger(Id));
  AddTo('actividades', Row);
end;

procedure TCreateInvoice.AddItem(const Description: string; const Quantity, UnitPrice, Discount, IvaRate: Double; Subtotal: Currency);
var
  Row: IFacturearJson;
begin
  Row := JsonObject;
  Row.Put('description', JsonText(Description));
  Row.Put('quantity', JsonNumber(Quantity));
  Row.Put('unitPrice', JsonNumber(UnitPrice));
  Row.Put('discount', JsonNumber(Discount));
  Row.Put('ivaRate', JsonNumber(IvaRate));
  Row.Put('subtotal', JsonMoney(Subtotal));
  AddTo('items', Row);
end;

procedure TCreateInvoice.AddCbteAsoc(Tipo, PtoVta: Integer; Nro: Int64; const Cuit: string = ''; const CbteFch: string = '');
var
  Row: IFacturearJson;
begin
  Row := JsonObject;
  Row.Put('tipo', JsonInteger(Tipo));
  Row.Put('ptoVta', JsonInteger(PtoVta));
  Row.Put('nro', JsonInteger(Nro));
  if Cuit <> '' then
    Row.Put('cuit', JsonText(Cuit));
  if CbteFch <> '' then
    Row.Put('cbteFch', JsonText(CbteFch));
  AddTo('cbtesAsoc', Row);
end;

procedure TCreateInvoice.SetPeriodoAsoc(const FchDesde, FchHasta: string);
var
  Period: IFacturearJson;
begin
  Period := JsonObject;
  Period.Put('fchDesde', JsonText(FchDesde));
  Period.Put('fchHasta', JsonText(FchHasta));
  FJson.Put('periodoAsoc', Period);
end;

function NewInvoice: IFacturearCreateInvoice;
begin
  Result := TCreateInvoice.New;
end;

{ ---- Respuestas ---- }

function ReadStrings(const Json: IFacturearJson): TFacturearStringArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Json.Count);
  for I := 0 to Json.Count - 1 do
    Result[I] := Json.Item(I).AsString;
end;

function ReadPagination(const Json: IFacturearJson): TFacturearPagination;
begin
  Result.Page := Json['page'].AsInteger;
  Result.Limit := Json['limit'].AsInteger;
  Result.TotalCount := Json['totalCount'].AsInteger;
  Result.TotalPages := Json['totalPages'].AsInteger;
  Result.HasNextPage := Json['hasNextPage'].AsBoolean;
  Result.HasPrevPage := Json['hasPrevPage'].AsBoolean;
end;

function ReadInvoice(const Json: IFacturearJson): TFacturearInvoice;
begin
  Result.Id := Json['id'].AsString;
  Result.Environment := Json['environment'].AsString;
  Result.Status := Json['status'].AsString;
  Result.Amount := Json['amount'].AsCurrency;
  Result.VoucherNumber := Json['voucherNumber'].AsInteger;
  Result.PtoVta := Json['ptoVta'].AsInteger;
  Result.InvoiceType := Json['invoiceType'].AsInteger;
  Result.Description := Json['description'].AsString;
  Result.ErrorMessage := Json['errorMessage'].AsString;
  Result.VoidedBy := Json['voidedBy'].AsString;
  Result.CreatedAt := Json['createdAt'].AsString;
  Result.UpdatedAt := Json['updatedAt'].AsString;
  Result.Json := Json;
end;

function ReadBatchItem(const Json: IFacturearJson): TFacturearBatchItem;
begin
  Result.Id := Json['id'].AsString;
  Result.Status := Json['status'].AsString;
  Result.Order := Json['order'].AsInteger;
  Result.RequestBody := Json['requestBody'];
  Result.ResponseBody := Json['responseBody'];
  Result.Json := Json;
end;

function ReadBatch(const Json: IFacturearJson): TFacturearBatch;
var
  Rows: IFacturearJson;
  I: Integer;
begin
  Result.Id := Json['id'].AsString;
  Result.Status := Json['status'].AsString;
  Result.Environment := Json['environment'].AsString;
  Result.TotalItems := Json['totalItems'].AsInteger;
  Result.ProcessedItems := Json['processedItems'].AsInteger;
  Result.SuccessfulItems := Json['successfulItems'].AsInteger;
  Result.FailedItems := Json['failedItems'].AsInteger;
  Result.CreatedAt := Json['createdAt'].AsString;
  Result.UpdatedAt := Json['updatedAt'].AsString;
  Rows := Json['items'];
  if not Json.Has('items') then
    Rows := Json['jobs'];  // asi se llaman en la lista de lotes
  Result.Items := nil;
  SetLength(Result.Items, Rows.Count);
  for I := 0 to Rows.Count - 1 do
    Result.Items[I] := ReadBatchItem(Rows.Item(I));
  Result.Json := Json;
end;

function ReadWebhook(const Json: IFacturearJson): TFacturearWebhook;
begin
  Result.Id := Json['id'].AsString;
  Result.Url := Json['url'].AsString;
  Result.Events := ReadStrings(Json['events']);
  Result.IsActive := Json['isActive'].AsBoolean;
  Result.Secret := Json['secret'].AsString;
  Result.Json := Json;
end;

function CaeOf(const Invoice: TFacturearInvoice): TFacturearCae;
var
  Detail: IFacturearJson;
begin
  Result.Cae := '';
  Result.ExpiresAt := '';
  if Invoice.Json = nil then
    Exit;
  Detail := Invoice.Json['feCabResp']['FeDetResp']['FECAEDetResponse'];
  if (Detail.Kind = jkArray) and (Detail.Count > 0) then
    Detail := Detail.Item(0);
  Result.Cae := Detail['CAE'].AsString;
  if Result.Cae <> '' then
    Result.ExpiresAt := Detail['CAEFchVto'].AsString;
end;

function ErrorMessagesOf(const Item: TFacturearBatchItem): TFacturearStringArray;
var
  Reason: IFacturearJson;
begin
  Result := nil;
  if Item.ResponseBody = nil then
    Exit;
  Reason := Item.ResponseBody['errorMessages'];
  if (Reason.AsString = '') or ((Reason.Kind = jkArray) and (Reason.Count = 0)) then
    Reason := Item.ResponseBody['error'];
  if Reason.Kind = jkArray then
    Result := ReadStrings(Reason)
  else if Reason.AsString <> '' then
  begin
    SetLength(Result, 1);
    Result[0] := Reason.AsString;
  end;
end;

function HeaderValue(const Response: TFacturearResponse; const Name: string): string;
var
  Lines: TStringList;
  I: Integer;
begin
  Result := '';
  Lines := TStringList.Create;
  try
    Lines.Text := Response.Headers;
    for I := 0 to Lines.Count - 1 do
      if SameText(Copy(Lines[I], 1, Length(Name) + 1), Name + ':') then
      begin
        Result := Trim(Copy(Lines[I], Length(Name) + 2, Length(Lines[I])));
        Exit;
      end;
  finally
    Lines.Free;
  end;
end;

{ ---- Errores ---- }

function EFacturearApi.GetResolution: string;
begin
  Result := FBody['resolution'].AsString;
end;

function EFacturearApi.GetDetails: IFacturearJson;
begin
  Result := FBody['details'];
end;

function NewApiError(Status: Integer; const Code, Text: string; const Body: IFacturearJson; const IdempotencyKey: string): EFacturearApi;
begin
  Result := EFacturearApi.Create(Text);
  Result.FStatus := Status;
  Result.FCode := Code;
  Result.FBody := Body;
  Result.FIdempotencyKey := IdempotencyKey;
end;

function NewRejection(const Item: TFacturearBatchItem; const BatchId: string): EFacturearRejected;
var
  Messages: TFacturearStringArray;
  Text: string;
  I: Integer;
begin
  Messages := ErrorMessagesOf(Item);
  Text := '';
  for I := 0 to Length(Messages) - 1 do
  begin
    if I > 0 then
      Text := Text + '; ';
    Text := Text + Messages[I];
  end;
  if Text = '' then
    Text := 'La factura fue rechazada';
  Result := EFacturearRejected.Create(Text);
  Result.FMessages := Messages;
  Result.FBatchId := BatchId;
  Result.FItem := Item;
end;

function NewBatchTimeout(const BatchId: string): EFacturearBatchTimeout;
begin
  Result := EFacturearBatchTimeout.Create('El lote ' + BatchId +
    Msg(' no termin\u00f3 a tiempo. Seguilo con Batches.Wait y no emitas la factura de nuevo: todav\u00eda puede salir autorizada.'));
  Result.FBatchId := BatchId;
end;

{ ---- WinHttp ---- }

type
  TWinHttp = class(TInterfacedObject, IFacturearTransport)
  public
    function Send(const Method, Url, Headers: string; const Body: TFacturearBytes; TimeoutMs: Integer): TFacturearResponse;
  end;

{ Aparte de Send, para que los objetos COM se liberen antes de CoUninitialize. }
function SendWithWinHttp(const Method, Url, Headers: string; const Body: TFacturearBytes; TimeoutMs: Integer): TFacturearResponse;
var
  Http, Data: Variant;
  Name, Value: WideString;  // en variables: Free Pascal mezcla los argumentos si son expresiones
  Lines: TStringList;
  Bytes: Pointer;
  I, Colon, Size: Integer;
begin
  Http := CreateOleObject('WinHttp.WinHttpRequest.5.1');
  Http.SetTimeouts(TimeoutMs, TimeoutMs, TimeoutMs, TimeoutMs);
  Name := WideString(Method);
  Value := WideString(Url);
  Http.Open(Name, Value, False);
  Http.Option[6] := False;  // no seguir redirecciones: la clave no puede terminar en otro servidor
  Http.Option[9] := 2048;   // TLS 1.2: Windows 7 y 8 no lo usan si no se pide
  Lines := TStringList.Create;
  try
    Lines.Text := Headers;
    for I := 0 to Lines.Count - 1 do
    begin
      Colon := Pos(':', Lines[I]);
      Name := WideString(Copy(Lines[I], 1, Colon - 1));
      Value := WideString(Trim(Copy(Lines[I], Colon + 1, Length(Lines[I]))));
      Http.SetRequestHeader(Name, Value);
    end;
  finally
    Lines.Free;
  end;
  // Bytes y no texto: WinHttp recodifica los strings
  if Length(Body) = 0 then
    Http.Send
  else
  begin
    Data := VarArrayCreate([0, Length(Body) - 1], varByte);
    Bytes := VarArrayLock(Data);
    try
      Move(Body[0], Bytes^, Length(Body));
    finally
      VarArrayUnlock(Data);
    end;
    Http.Send(Data);
  end;
  Result.Status := Http.Status;
  Result.Headers := Http.GetAllResponseHeaders;
  Result.Body := nil;
  Data := Http.ResponseBody;
  if VarIsArray(Data) then
  begin
    Size := VarArrayHighBound(Data, 1) - VarArrayLowBound(Data, 1) + 1;
    if Size > 0 then
    begin
      SetLength(Result.Body, Size);
      Bytes := VarArrayLock(Data);
      try
        Move(Bytes^, Result.Body[0], Size);
      finally
        VarArrayUnlock(Data);
      end;
    end;
  end;
end;

function TWinHttp.Send(const Method, Url, Headers: string; const Body: TFacturearBytes; TimeoutMs: Integer): TFacturearResponse;
var
  Initialized: Boolean;
begin
  // COM se inicia por hilo. Si el hilo ya lo tiene en otro modo, falla y sirve igual
  Initialized := Succeeded(CoInitialize(nil));
  try
    Result := SendWithWinHttp(Method, Url, Headers, Body, TimeoutMs);
  finally
    if Initialized then
      CoUninitialize;
  end;
end;

{ ---- Cliente ---- }

type
  { Lo que usan Invoices, Batches y Webhooks. }
  ICore = interface
    function Request(const Method, Path: string; const Body: IFacturearJson = nil;
      const IdempotencyKey: string = NO_KEY; const Accept: string = 'application/json'): TFacturearResponse;
    { Un pedido con la respuesta JSON ya leida; Kind es lo que tiene que venir. }
    function Call(const Method, Path: string; const Body: IFacturearJson = nil; Kind: TFacturearJsonKind = jkObject): IFacturearJson;
    function Queue(const Method, Path: string; const Body: IFacturearJson; const IdempotencyKey: string): TFacturearQueued;
  end;

  TClient = class(TInterfacedObject, IFacturear, ICore)
  private
    FApiKey: string;
    FBaseUrl: string;
    FTimeoutMs: Integer;
    FMaxRetries: Integer;
    FTransport: IFacturearTransport;
  public
    constructor New(const ApiKey, BaseUrl: string; TimeoutMs, MaxRetries: Integer; const Transport: IFacturearTransport);
    function Invoices: IFacturearInvoices;
    function Batches: IFacturearBatches;
    function Webhooks: IFacturearWebhooks;
    function Request(const Method, Path: string; const Body: IFacturearJson = nil;
      const IdempotencyKey: string = NO_KEY; const Accept: string = 'application/json'): TFacturearResponse;
    function Call(const Method, Path: string; const Body: IFacturearJson = nil; Kind: TFacturearJsonKind = jkObject): IFacturearJson;
    function Queue(const Method, Path: string; const Body: IFacturearJson; const IdempotencyKey: string): TFacturearQueued;
  end;

  { El cliente no los guarda: los crea cada vez, asi no hay referencias en circulo. }
  TInvoices = class(TInterfacedObject, IFacturearInvoices)
  private
    FCore: ICore;
  public
    constructor New(const Core: ICore);
    function IFacturearInvoices.Create = CreateOne;
    function CreateOne(const Invoice: IFacturearCreateInvoice; const IdempotencyKey: string): TFacturearQueued;
    function CreateBatch(const Invoices: array of IFacturearCreateInvoice; const IdempotencyKey: string): TFacturearQueued;
    function CreateAndWait(const Invoice: IFacturearCreateInvoice; const IdempotencyKey: string; WaitMs, PollMs: Integer): TFacturearInvoice;
    function List(Page, Limit: Integer): TFacturearInvoiceList; overload;
    function List(const Filter: TFacturearInvoiceFilter; Page, Limit: Integer): TFacturearInvoiceList; overload;
    function Get(const Id: string): TFacturearInvoice;
    function Pdf(const Id: string): TFacturearBytes;
    function Xml(const Id: string): string;
    function Email(const Id: string; const Addresses: array of string; const Text: string): TFacturearStringArray;
    function Void(const Id: string; const IdempotencyKey: string): TFacturearQueued;
    function VoidAndWait(const Id: string; const IdempotencyKey: string; WaitMs, PollMs: Integer): TFacturearInvoice;
  end;

  TBatches = class(TInterfacedObject, IFacturearBatches)
  private
    FCore: ICore;
  public
    constructor New(const Core: ICore);
    function Get(const Id: string): TFacturearBatch;
    function List(Page, Limit: Integer): TFacturearBatchList;
    function Add(const Id: string; const Invoices: array of IFacturearCreateInvoice; const IdempotencyKey: string): TFacturearQueued;
    function RetryItem(const BatchId, ItemId: string): TFacturearRetry;
    function Wait(const Id: string; WaitMs, PollMs: Integer): TFacturearBatch;
  end;

  TWebhooks = class(TInterfacedObject, IFacturearWebhooks)
  private
    FCore: ICore;
  public
    constructor New(const Core: ICore);
    function IFacturearWebhooks.Create = CreateOne;
    function List: TFacturearWebhookArray;
    function CreateOne(const Url: string; const Events: array of string; const Headers: IFacturearJson): TFacturearWebhook;
    function Update(const Id: string; const Changes: IFacturearJson): TFacturearWebhook;
    function Delete(const Id: string): Boolean;
  end;

function NewIdempotencyKey: string;
var
  Id: TGUID;
begin
  if CreateGUID(Id) <> S_OK then
    raise EFacturear.Create('Windows no pudo generar un UUID');
  Result := LowerCase(Copy(GUIDToString(Id), 2, 36));
end;

{ La clave que se va a mandar. Una vacia es un error: sin clave, reintentar duplicaria la factura. }
function ResolveKey(const IdempotencyKey: string): string;
begin
  Result := IdempotencyKey;
  if Result = NEW_KEY then
    Result := NewIdempotencyKey;
  if (Trim(Result) = '') or (Length(Result) > 255) or not IsPrintableAscii(Result) then
    raise EFacturear.Create('IdempotencyKey tiene que tener entre 1 y 255 caracteres ASCII imprimibles');
end;

{ Un id dentro de la ruta. }
function Segment(const Id: string): string;
begin
  if Trim(Id) = '' then
    raise EFacturear.Create('Falta el id');
  Result := UrlEncode(Id);
end;

{ En milisegundos, o -1 si la respuesta no dice cuanto esperar. }
function RetryAfterMs(const Response: TFacturearResponse): Integer;
var
  Text: string;
  Seconds: Double;
  Code: Integer;
begin
  Result := -1;
  Text := HeaderValue(Response, 'Retry-After');
  if Text = '' then
    Exit;
  Val(Text, Seconds, Code);
  if (Code <> 0) or (Seconds < 0) then
    Exit;
  if Seconds > MaxWaitMs / 1000 then
    Result := MaxWaitMs
  else
    Result := Round(Seconds * 1000);
end;

{ Medio segundo, uno, dos... hasta ocho, con 25% de variacion para que no reintenten todos juntos. }
function BackoffMs(Attempt: Integer): Integer;
begin
  Result := 8000;
  if Attempt < 4 then
    Result := 500 shl Attempt;
  Result := Result * (750 + Integer(GetTickCount mod 501)) div 1000;
end;

function HostOf(const Url: string): string;
var
  Position: Integer;
begin
  Result := Url;
  Position := Pos('://', Result);
  if Position > 0 then
    Result := Copy(Result, Position + 3, Length(Result));
  Position := Pos('/', Result);
  if Position > 0 then
    Result := Copy(Result, 1, Position - 1);
end;

constructor TClient.New(const ApiKey, BaseUrl: string; TimeoutMs, MaxRetries: Integer; const Transport: IFacturearTransport);
begin
  inherited Create;
  FApiKey := ApiKey;
  if FApiKey = '' then
    FApiKey := GetEnvironmentVariable('FACTUREAR_API_KEY');
  FApiKey := Trim(FApiKey);
  if FApiKey = '' then
    raise EFacturear.Create('Falta la API key. Creala en https://www.facture.ar/app/api-keys y pasala en ApiKey o en FACTUREAR_API_KEY.');
  if not IsPrintableAscii(FApiKey) then
    raise EFacturear.Create(Msg('La API key tiene caracteres inv\u00e1lidos. Copiala de nuevo desde https://www.facture.ar/app/api-keys'));
  FBaseUrl := BaseUrl;
  while (FBaseUrl <> '') and (FBaseUrl[Length(FBaseUrl)] = '/') do
    SetLength(FBaseUrl, Length(FBaseUrl) - 1);
  FTimeoutMs := TimeoutMs;
  FMaxRetries := MaxRetries;
  FTransport := Transport;
  if FTransport = nil then
    FTransport := TWinHttp.Create;
end;

function TClient.Invoices: IFacturearInvoices;
begin
  Result := TInvoices.New(Self);
end;

function TClient.Batches: IFacturearBatches;
begin
  Result := TBatches.New(Self);
end;

function TClient.Webhooks: IFacturearWebhooks;
begin
  Result := TWebhooks.New(Self);
end;

function TClient.Request(const Method, Path: string; const Body: IFacturearJson = nil;
  const IdempotencyKey: string = NO_KEY; const Accept: string = 'application/json'): TFacturearResponse;
var
  Verb, Key, Headers, Cause, Code, Text: string;
  Payload: TFacturearBytes;
  Repeatable, Last, Answered: Boolean;
  Attempt, Pause: Integer;
  Problem: IFacturearJson;
  ConnectionError: EFacturearConnection;
begin
  Verb := UpperCase(Method);
  Key := '';
  if IdempotencyKey <> NO_KEY then
    Key := ResolveKey(IdempotencyKey);
  Headers := 'x-api-key: ' + FApiKey + #13#10 + 'accept: ' + Accept + #13#10 + 'user-agent: facturear-delphi/' + FACTUREAR_VERSION;
  if Key <> '' then
    Headers := Headers + #13#10 + 'idempotency-key: ' + Key;
  Payload := nil;
  if Body <> nil then
  begin
    Headers := Headers + #13#10 + 'content-type: application/json';
    Payload := WideToUtf8(JsonToWide(Body));
  end;
  // Un POST sin clave podria repetir la operacion: ese no se reintenta ante un corte o un 5xx
  Repeatable := (Verb <> 'POST') or (Key <> '');

  Attempt := 0;
  while True do
  begin
    Last := Attempt >= FMaxRetries;
    Answered := False;
    Cause := '';
    try
      Result := FTransport.Send(Verb, FBaseUrl + Path, Headers, Payload, FTimeoutMs);
      Answered := True;
    except
      on E: Exception do
        Cause := StringReplace(Trim(E.Message), FApiKey, '***', [rfReplaceAll]);
    end;
    if not Answered then
    begin
      if Last or not Repeatable then
      begin
        ConnectionError := EFacturearConnection.Create('No hubo respuesta de ' + HostOf(FBaseUrl) + ': ' + Cause);
        ConnectionError.FCause := Cause;
        ConnectionError.FIdempotencyKey := Key;
        raise ConnectionError;
      end;
      Sleep(BackoffMs(Attempt));
    end
    else
    begin
      if (Result.Status >= 200) and (Result.Status < 300) then
        Exit;
      Problem := TryParseJson(Utf8ToWide(Result.Body));
      if Problem = nil then
        Problem := JsonObject;
      Code := Problem['code'].AsString;
      if Code = '' then
        Code := 'http_' + IntToStr(Result.Status);
      Pause := RetryAfterMs(Result);
      if Last or not (((Result.Status = 429) and (Pause >= 0)) or
        ((Result.Status = 409) and (Code = 'IDEMPOTENCY_KEY_IN_PROGRESS')) or
        ((Result.Status >= 500) and Repeatable)) then
      begin
        Text := Problem['detail'].AsString;
        if Text = '' then
          Text := Problem['message'].AsString;
        if Text = '' then
          Text := Problem['error'].AsString;
        if Text = '' then
          Text := 'HTTP ' + IntToStr(Result.Status);
        raise NewApiError(Result.Status, Code, Text, Problem, Key);
      end;
      if Pause < 0 then
        Pause := BackoffMs(Attempt);
      Sleep(Pause);
    end;
    Inc(Attempt);
  end;
end;

function Decode(const Response: TFacturearResponse; Kind: TFacturearJsonKind; const IdempotencyKey: string): IFacturearJson;
begin
  Result := TryParseJson(Utf8ToWide(Response.Body));
  if (Result = nil) or (Result.Kind <> Kind) then
    raise NewApiError(Response.Status, 'http_' + IntToStr(Response.Status), 'La respuesta de la API no es el JSON esperado', JsonObject, IdempotencyKey);
end;

function TClient.Call(const Method, Path: string; const Body: IFacturearJson = nil; Kind: TFacturearJsonKind = jkObject): IFacturearJson;
begin
  Result := Decode(Request(Method, Path, Body), Kind, '');
end;

function TClient.Queue(const Method, Path: string; const Body: IFacturearJson; const IdempotencyKey: string): TFacturearQueued;
var
  Key: string;
  Response: TFacturearResponse;
  Json: IFacturearJson;
begin
  Key := ResolveKey(IdempotencyKey);
  Response := Request(Method, Path, Body, Key);
  Json := Decode(Response, jkObject, Key);
  Result.Status := Json['status'].AsString;
  Result.BatchId := Json['batchId'].AsString;
  Result.Batch := Json['batch'].AsBoolean;
  Result.Count := Json['count'].AsInteger;
  Result.Message := Json['message'].AsString;
  Result.Voids := Json['voids'].AsString;
  Result.IdempotencyKey := Key;
  Result.Replayed := HeaderValue(Response, 'Idempotent-Replayed') = 'true';
  Result.Json := Json;
end;

function NewFacturear(const ApiKey: string = ''; const BaseUrl: string = 'https://www.facture.ar';
  TimeoutMs: Integer = 30000; MaxRetries: Integer = 3; const Transport: IFacturearTransport = nil): IFacturear;
begin
  Result := TClient.New(ApiKey, BaseUrl, TimeoutMs, MaxRetries, Transport);
end;

function BodyOf(const Invoice: IFacturearCreateInvoice): IFacturearJson;
begin
  if Invoice = nil then
    raise EFacturear.Create('Falta la factura: creala con NewInvoice');
  Result := Invoice.Json;
end;

function BodiesOf(const Invoices: array of IFacturearCreateInvoice): IFacturearJson;
var
  I: Integer;
begin
  Result := JsonArray;
  for I := 0 to High(Invoices) do
    Result.Add(BodyOf(Invoices[I]));
end;

function PageQuery(Page, Limit: Integer): string;
begin
  Result := '?page=' + IntToStr(Page) + '&limit=' + IntToStr(Limit);
end;

function WaitForBatch(const Core: ICore; const Id: string; WaitMs, PollMs: Integer): TFacturearBatch;
var
  Start, Left: Int64;
begin
  Start := GetTickCount;
  while True do
  begin
    Result := ReadBatch(Core.Call('GET', '/api/invoices/batches/' + Segment(Id)));
    if (Result.Status <> 'pending') and (Result.Status <> 'processing') then
      Exit;
    Left := Int64(GetTickCount) - Start;
    if Left < 0 then
      Left := Left + Int64($100000000);  // GetTickCount vuelve a cero cada 49 dias
    Left := WaitMs - Left;
    if Left <= 0 then
      raise NewBatchTimeout(Id);
    if Left > PollMs then
      Left := PollMs;
    if Left < 1 then
      Left := 1;
    Sleep(Left);
  end;
end;

{ Espera el lote de una sola factura y la devuelve autorizada. }
function WaitForInvoice(const Core: ICore; const Queued: TFacturearQueued; WaitMs, PollMs: Integer): TFacturearInvoice;
var
  Batch: TFacturearBatch;
  InvoiceId: IFacturearJson;
begin
  try
    Batch := WaitForBatch(Core, Queued.BatchId, WaitMs, PollMs);
    if Length(Batch.Items) = 0 then
      raise EFacturear.Create('El lote ' + Queued.BatchId + ' no tiene facturas');
    InvoiceId := Batch.Items[0].ResponseBody['invoiceId'];
    if (Batch.Items[0].Status <> 'completed') or (InvoiceId.Kind <> jkString) then
      raise NewRejection(Batch.Items[0], Queued.BatchId);
    Result := ReadInvoice(Core.Call('GET', '/api/invoices/' + Segment(InvoiceId.AsString)));
  except
    on E: EFacturear do
    begin
      // La factura ya esta encolada: quien reintente tiene que hacerlo con esta misma clave
      E.FIdempotencyKey := Queued.IdempotencyKey;
      raise;
    end;
  end;
end;

{ ---- Invoices ---- }

constructor TInvoices.New(const Core: ICore);
begin
  inherited Create;
  FCore := Core;
end;

function TInvoices.CreateOne(const Invoice: IFacturearCreateInvoice; const IdempotencyKey: string): TFacturearQueued;
begin
  Result := FCore.Queue('POST', '/api/invoices', BodyOf(Invoice), IdempotencyKey);
end;

function TInvoices.CreateBatch(const Invoices: array of IFacturearCreateInvoice; const IdempotencyKey: string): TFacturearQueued;
begin
  Result := FCore.Queue('POST', '/api/invoices', BodiesOf(Invoices), IdempotencyKey);
end;

function TInvoices.CreateAndWait(const Invoice: IFacturearCreateInvoice; const IdempotencyKey: string; WaitMs, PollMs: Integer): TFacturearInvoice;
begin
  Result := WaitForInvoice(FCore, CreateOne(Invoice, IdempotencyKey), WaitMs, PollMs);
end;

function TInvoices.List(Page, Limit: Integer): TFacturearInvoiceList;
var
  Filter: TFacturearInvoiceFilter;  // solo tiene strings, que nacen vacios
begin
  Result := List(Filter, Page, Limit);
end;

function TInvoices.List(const Filter: TFacturearInvoiceFilter; Page, Limit: Integer): TFacturearInvoiceList;
var
  Query: string;
  Json, Rows: IFacturearJson;
  I: Integer;

  procedure AddFilter(const Name, Value: string);
  begin
    if Value <> '' then
      Query := Query + '&' + Name + '=' + UrlEncode(Value);
  end;

begin
  Query := PageQuery(Page, Limit);
  AddFilter('status', Filter.Status);
  AddFilter('cuit', Filter.Cuit);
  AddFilter('cuitId', Filter.CuitId);
  AddFilter('comprobante', Filter.Comprobante);
  AddFilter('tipo', Filter.Tipo);
  AddFilter('receptor', Filter.Receptor);
  AddFilter('search', Filter.Search);
  Json := FCore.Call('GET', '/api/invoices' + Query);
  Rows := Json['invoices'];
  Result.Invoices := nil;
  SetLength(Result.Invoices, Rows.Count);
  for I := 0 to Rows.Count - 1 do
    Result.Invoices[I] := ReadInvoice(Rows.Item(I));
  Result.Pagination := ReadPagination(Json['pagination']);
end;

function TInvoices.Get(const Id: string): TFacturearInvoice;
begin
  Result := ReadInvoice(FCore.Call('GET', '/api/invoices/' + Segment(Id)));
end;

function TInvoices.Pdf(const Id: string): TFacturearBytes;
begin
  Result := FCore.Request('GET', '/api/invoices/' + Segment(Id) + '/pdf?download=true', nil, NO_KEY, 'application/pdf').Body;
end;

function TInvoices.Xml(const Id: string): string;
begin
  Result := WideToStr(Utf8ToWide(FCore.Request('GET', '/api/invoices/' + Segment(Id) + '/xml', nil, NO_KEY, 'application/xml').Body));
end;

function TInvoices.Email(const Id: string; const Addresses: array of string; const Text: string): TFacturearStringArray;
var
  Body, Recipients: IFacturearJson;
  I: Integer;
begin
  Recipients := JsonArray;
  for I := 0 to High(Addresses) do
    Recipients.Add(JsonText(Addresses[I]));
  Body := JsonObject;
  Body.Put('to', Recipients);
  if Text <> '' then
    Body.Put('message', JsonText(Text));
  Result := ReadStrings(FCore.Call('POST', '/api/invoices/' + Segment(Id) + '/email', Body)['to']);
end;

function TInvoices.Void(const Id: string; const IdempotencyKey: string): TFacturearQueued;
begin
  Result := FCore.Queue('POST', '/api/invoices/' + Segment(Id) + '/credit-note', nil, IdempotencyKey);
end;

function TInvoices.VoidAndWait(const Id: string; const IdempotencyKey: string; WaitMs, PollMs: Integer): TFacturearInvoice;
begin
  Result := WaitForInvoice(FCore, Void(Id, IdempotencyKey), WaitMs, PollMs);
end;

{ ---- Batches ---- }

constructor TBatches.New(const Core: ICore);
begin
  inherited Create;
  FCore := Core;
end;

function TBatches.Get(const Id: string): TFacturearBatch;
begin
  Result := ReadBatch(FCore.Call('GET', '/api/invoices/batches/' + Segment(Id)));
end;

function TBatches.List(Page, Limit: Integer): TFacturearBatchList;
var
  Json, Rows: IFacturearJson;
  I: Integer;
begin
  Json := FCore.Call('GET', '/api/invoices/batches' + PageQuery(Page, Limit));
  Rows := Json['batches'];
  Result.Batches := nil;
  SetLength(Result.Batches, Rows.Count);
  for I := 0 to Rows.Count - 1 do
    Result.Batches[I] := ReadBatch(Rows.Item(I));
  Result.Pagination := ReadPagination(Json['pagination']);
end;

function TBatches.Add(const Id: string; const Invoices: array of IFacturearCreateInvoice; const IdempotencyKey: string): TFacturearQueued;
begin
  Result := FCore.Queue('PATCH', '/api/invoices/batches/' + Segment(Id), BodiesOf(Invoices), IdempotencyKey);
end;

function TBatches.RetryItem(const BatchId, ItemId: string): TFacturearRetry;
var
  Json: IFacturearJson;
begin
  Json := FCore.Call('POST', '/api/invoices/batches/' + Segment(BatchId) + '/items/' + Segment(ItemId) + '/retry');
  Result.Success := Json['success'].AsBoolean;
  Result.ItemId := Json['itemId'].AsString;
  Result.NewStatus := Json['newStatus'].AsString;
  Result.ManualRetryCount := Json['manualRetryCount'].AsInteger;
end;

function TBatches.Wait(const Id: string; WaitMs, PollMs: Integer): TFacturearBatch;
begin
  Result := WaitForBatch(FCore, Id, WaitMs, PollMs);
end;

{ ---- Webhooks ---- }

constructor TWebhooks.New(const Core: ICore);
begin
  inherited Create;
  FCore := Core;
end;

function TWebhooks.List: TFacturearWebhookArray;
var
  Json: IFacturearJson;
  I: Integer;
begin
  Json := FCore.Call('GET', '/api/webhooks', nil, jkArray);
  Result := nil;
  SetLength(Result, Json.Count);
  for I := 0 to Json.Count - 1 do
    Result[I] := ReadWebhook(Json.Item(I));
end;

function TWebhooks.CreateOne(const Url: string; const Events: array of string; const Headers: IFacturearJson): TFacturearWebhook;
var
  Body, Names: IFacturearJson;
  I: Integer;
begin
  Names := JsonArray;
  for I := 0 to High(Events) do
    Names.Add(JsonText(Events[I]));
  Body := JsonObject;
  Body.Put('url', JsonText(Url));
  Body.Put('events', Names);
  if Headers <> nil then
    Body.Put('headers', Headers);
  Result := ReadWebhook(FCore.Call('POST', '/api/webhooks', Body));
end;

function TWebhooks.Update(const Id: string; const Changes: IFacturearJson): TFacturearWebhook;
begin
  Result := ReadWebhook(FCore.Call('PUT', '/api/webhooks/' + Segment(Id), Changes));
end;

function TWebhooks.Delete(const Id: string): Boolean;
begin
  Result := FCore.Call('DELETE', '/api/webhooks/' + Segment(Id))['success'].AsBoolean;
end;

{ ---- Firma de los avisos ---- }

const
  BCRYPT_ALG_HANDLE_HMAC_FLAG = 8;

function BCryptOpenAlgorithmProvider(out Algorithm: Pointer; Id, Provider: PWideChar; Flags: LongWord): Longint; stdcall; external 'bcrypt.dll';
function BCryptCloseAlgorithmProvider(Algorithm: Pointer; Flags: LongWord): Longint; stdcall; external 'bcrypt.dll';
function BCryptCreateHash(Algorithm: Pointer; out Hash: Pointer; Buffer: Pointer; BufferSize: LongWord;
  Secret: Pointer; SecretSize, Flags: LongWord): Longint; stdcall; external 'bcrypt.dll';
function BCryptHashData(Hash, Data: Pointer; Size, Flags: LongWord): Longint; stdcall; external 'bcrypt.dll';
function BCryptFinishHash(Hash, Digest: Pointer; Size, Flags: LongWord): Longint; stdcall; external 'bcrypt.dll';
function BCryptDestroyHash(Hash: Pointer): Longint; stdcall; external 'bcrypt.dll';

procedure CheckCrypt(Status: Longint);
begin
  if Status <> 0 then
    raise EFacturear.Create('Windows no pudo calcular la firma: ' + IntToHex(Status, 8));
end;

{ HMAC-SHA256 de Prefix seguido de Data, en hexadecimal. }
function HmacSha256(const Secret, Prefix, Data: TFacturearBytes): string;
var
  Algorithm, Hash: Pointer;
  Digest: array[0..31] of Byte;
  I: Integer;
begin
  CheckCrypt(BCryptOpenAlgorithmProvider(Algorithm, PWideChar(WideString('SHA256')), nil, BCRYPT_ALG_HANDLE_HMAC_FLAG));
  try
    CheckCrypt(BCryptCreateHash(Algorithm, Hash, nil, 0, Pointer(Secret), Length(Secret), 0));
    try
      CheckCrypt(BCryptHashData(Hash, Pointer(Prefix), Length(Prefix), 0));
      CheckCrypt(BCryptHashData(Hash, Pointer(Data), Length(Data), 0));
      CheckCrypt(BCryptFinishHash(Hash, @Digest[0], SizeOf(Digest), 0));
    finally
      BCryptDestroyHash(Hash);
    end;
  finally
    BCryptCloseAlgorithmProvider(Algorithm, 0);
  end;
  Result := '';
  for I := 0 to High(Digest) do
    Result := Result + LowerCase(IntToHex(Digest[I], 2));
end;

{ Tarda lo mismo aunque difieran en el primer caracter. }
function SameDigest(const A, B: string): Boolean;
var
  I, Difference: Integer;
begin
  Result := False;
  if Length(A) <> Length(B) then
    Exit;
  Difference := 0;
  for I := 1 to Length(A) do
    Difference := Difference or (Ord(A[I]) xor Ord(B[I]));
  Result := Difference = 0;
end;

function UnixNow: Int64;
var
  Now: TFileTime;
begin
  GetSystemTimeAsFileTime(Now);
  // Un TFileTime cuenta decimas de microsegundo desde 1601
  Result := ((Int64(Now.dwHighDateTime) shl 32) or Now.dwLowDateTime) div 10000000 - Int64(11644473600);
end;

function IsNumber(const Text: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to Length(Text) do
    if (Text[I] < '0') or (Text[I] > '9') then
      Exit;
  Result := Text <> '';
end;

function VerifyWebhook(const RawBody: TFacturearBytes; const Signature, Secret: string;
  ToleranceSeconds: Integer = 300; NowUnix: Int64 = 0): TFacturearWebhookEvent;
var
  Parts, Received: TStringList;
  Name, Value, Timestamp, Expected: string;
  Json: IFacturearJson;
  I, Equal: Integer;
  Matches: Boolean;
begin
  if Secret = '' then
    raise EFacturearWebhookSignature.Create('Falta el secreto de firma (whsec_...)');
  Timestamp := '';
  Matches := False;
  Received := nil;
  Parts := TStringList.Create;
  try
    Received := TStringList.Create;
    Parts.Text := StringReplace(Signature, ',', #13#10, [rfReplaceAll]);
    for I := 0 to Parts.Count - 1 do
    begin
      Equal := Pos('=', Parts[I]);
      Name := Trim(Copy(Parts[I], 1, Equal - 1));
      Value := Trim(Copy(Parts[I], Equal + 1, Length(Parts[I])));
      if (Name = 't') and IsNumber(Value) then
        Timestamp := Value;
      if (Name = 'v1') and (Value <> '') then
        Received.Add(LowerCase(Value));
    end;
    if (Timestamp = '') or (Received.Count = 0) then
      raise EFacturearWebhookSignature.Create(Msg('El header Facturear-Signature falta o est\u00e1 mal formado'));
    Expected := HmacSha256(WideToUtf8(WideString(Secret)), WideToUtf8(WideString(Timestamp + '.')), RawBody);
    for I := 0 to Received.Count - 1 do
      if SameDigest(Received[I], Expected) then
        Matches := True;
  finally
    Received.Free;
    Parts.Free;
  end;
  if not Matches then
    raise EFacturearWebhookSignature.Create('La firma no coincide');
  if NowUnix = 0 then
    NowUnix := UnixNow;
  if (ToleranceSeconds > 0) and (Abs(NowUnix - StrToInt64Def(Timestamp, 0)) > ToleranceSeconds) then
    raise EFacturearWebhookSignature.Create('El aviso es demasiado viejo');
  Json := ParseJson(RawBody);
  Result.Id := Json['id'].AsString;
  Result.Event := Json['event'].AsString;
  Result.Environment := Json['environment'].AsString;
  Result.Timestamp := Json['timestamp'].AsString;
  Result.Json := Json;
end;

function VerifyWebhook(const RawBody, Signature, Secret: string;
  ToleranceSeconds: Integer = 300; NowUnix: Int64 = 0): TFacturearWebhookEvent;
var
  Bytes: TFacturearBytes;
begin
  if SizeOf(Char) = 1 then
  begin
    SetLength(Bytes, Length(RawBody));
    Move(Pointer(RawBody)^, Pointer(Bytes)^, Length(RawBody));
  end
  else
    Bytes := WideToUtf8(WideString(RawBody));
  Result := VerifyWebhook(Bytes, Signature, Secret, ToleranceSeconds, NowUnix);
end;

initialization
  JsonFormat.DecimalSeparator := '.';

end.
