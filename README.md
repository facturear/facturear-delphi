# facturear-delphi

SDK de [facture.ar](https://www.facture.ar) para Delphi y Lazarus. Emite facturas electrónicas de ARCA (ex AFIP) con CAE: A, B, C, E y M, con sus notas de crédito y débito.

- Sin certificados ni WSAA en tu código: el CUIT se configura una vez en facture.ar.
- No duplica facturas: cada pedido lleva una `Idempotency-Key` y los reintentos usan la misma.
- Un solo archivo y ninguna dependencia: ni DLL, ni OpenSSL, ni componentes.
- Las pruebas en homologación son gratis y no tienen límite.

*In English: [below](#in-english).*

## Instalación

Está escrito para Delphi 7 o más nuevo y para Lazarus, en programas de 32 y 64 bits para Windows 7 SP1 o más nuevo. En [Desarrollo](#desarrollo) está qué probamos y qué no.

1. Bajá [el zip de la versión 0.1.0](https://github.com/facturear/facturear-delphi/archive/refs/tags/v0.1.0.zip) y descomprimilo.
2. Copiá `src/Facturear.pas` a la carpeta de tu proyecto y agregalo al proyecto.
3. Sumá `Facturear` al `uses` de la unidad donde facturás.

Creá una API key en [facture.ar/app/api-keys](https://www.facture.ar/app/api-keys) y guardala en la variable de entorno `FACTUREAR_API_KEY`, o pasala con `NewFacturear('test_sk_...')`. La clave define el entorno: con `test_sk_` las facturas son de prueba, sin valor fiscal; con `prod_sk_` son comprobantes reales. Emitir en producción por API necesita un [plan pago](https://www.facture.ar/precios).

## Emitir una factura

```pascal
program Emitir;

{$APPTYPE CONSOLE}

uses
  SysUtils, Facturear;

var
  Api: IFacturear;
  Datos: IFacturearCreateInvoice;
  Factura: TFacturearInvoice;
begin
  try
    Api := NewFacturear; // lee FACTUREAR_API_KEY

    Datos := NewInvoice;
    Datos.ImpTotal := 15000;
    Datos.Description := 'Clase de guitarra';

    Factura := Api.Invoices.CreateAndWait(Datos);
    WriteLn(Factura.VoucherNumber, ' ', CaeOf(Factura).Cae);
  except
    on E: EFacturear do
    begin
      WriteLn(E.Message);
      ExitCode := 1;
    end;
  end;
end.
```

Solo `ImpTotal` es obligatorio: el tipo de comprobante, el punto de venta y el concepto salen de la configuración de tu CUIT. Los campos tienen los nombres de ARCA y están todos en la [referencia de la API](https://docs.facture.ar/es/api-reference/index).

Una Factura B a un DNI, con el IVA discriminado y envío por mail:

```pascal
Datos := NewInvoice;
Datos.InvoiceType := FACTURA_B;
Datos.DocTipo := DOC_DNI;
Datos.DocNro := 30111222;
Datos.CondicionIVAReceptorId := 5;
Datos.ClientName := 'Juan Molina';
Datos.ImpNeto := 10000;
Datos.ImpIVA := 2100;
Datos.ImpTotal := 12100;
Datos.AddIva(IVA_21, 10000, 2100);
Datos.AddEmailTo('cliente@example.com');
Factura := Api.Invoices.CreateAndWait(Datos);
```

No hay nada que liberar: lo que se crea con `New...` son interfaces y lo que devuelve la API son records. Lo que un record no trae como campo está en su `Json`, por ejemplo `Factura.Json['cuit']['number'].AsString`.

Cada llamada espera la respuesta. En un formulario, hacela desde un `TThread` para no congelar la ventana. No hace falta `CoInitialize`: el SDK lo hace en cada pedido.

## Reintentar sin duplicar

El SDK reintenta solo los cortes, los `5xx` y los `429`, siempre con la misma clave. Si tu programa se puede caer en el medio, usá una clave propia, por ejemplo el número de pedido, y repetí el mismo pedido con ella:

```pascal
Factura := Api.Invoices.CreateAndWait(Datos, 'pedido-' + IntToStr(Pedido));
```

## Errores

Todos heredan de `EFacturear`.

| Error | Qué pasó | Qué hacer |
| --- | --- | --- |
| `EFacturearRejected` | ARCA la rechazó. El motivo está en `Messages` | Corregila y mandala con una clave nueva |
| `EFacturearBatchTimeout` | ARCA todavía no respondió | Seguí el lote con `Api.Batches.Wait(E.BatchId)`. No la emitas de nuevo: puede salir autorizada |
| `EFacturearApi` | La API no aceptó el pedido: `Status`, `Code`, `Message`, `Resolution` | Decidí según `Code` |
| `EFacturearConnection` | No hubo respuesta | Reintentá con `E.IdempotencyKey` |

Todos traen `IdempotencyKey` si el pedido llevaba una. Si `CreateAndWait` falla después de encolar la factura, reintentá con esa clave: con otra saldría una segunda.

## Todo lo que hace

| Método | Para qué |
| --- | --- |
| `Invoices.Create`, `CreateAndWait`, `CreateBatch` | Emitir una factura o hasta 500 juntas |
| `Invoices.List`, `Get`, `Pdf`, `Xml` | Buscar facturas y bajar el PDF o la respuesta de ARCA |
| `Invoices.Email` | Mandar el PDF por mail |
| `Invoices.Void`, `VoidAndWait` | Anular con una nota de crédito por el total |
| `Batches.Get`, `List`, `Add`, `Wait`, `RetryItem` | Seguir y completar lotes |
| `Webhooks.List`, `Create`, `Update`, `Delete` | Administrar avisos (con clave de producción) |
| `VerifyWebhook` | Comprobar la firma de un aviso |

Para guardar el PDF: `SaveBytes(Api.Invoices.Pdf(Factura.Id), 'factura.pdf')`.

## Webhooks

`VerifyWebhook` necesita el cuerpo tal como llegó, en bytes, antes de convertirlo de JSON. Sirve con WebBroker, Horse, Indy o lo que uses para recibir el POST:

```pascal
{ Devuelve el codigo HTTP para contestar. Cuerpo son los bytes tal como llegaron. }
function RecibirAviso(const Cuerpo: TFacturearBytes; const Firma: string): Integer;
var
  Aviso: TFacturearWebhookEvent;
begin
  try
    Aviso := VerifyWebhook(Cuerpo, Firma, SysUtils.GetEnvironmentVariable('FACTUREAR_WEBHOOK_SECRET'));
    if Aviso.Event = EVENT_INVOICE_COMPLETED then
      WriteLn(ErrOutput, Aviso.Json['invoice'].ToJson);
    Result := 200;
  except
    on E: EFacturearWebhookSignature do
      Result := 400;
  end;
end;
```

`Firma` es el header `Facturear-Signature`. En Delphi 7, `Cuerpo` puede ser directamente el `string` de `Request.Content`. El programa completo está en [`examples/Webhook.dpr`](examples/Webhook.dpr).

## In English

Delphi and Lazarus SDK for [facture.ar](https://www.facture.ar): issue Argentine electronic invoices (ARCA, formerly AFIP) and get the CAE, without handling WSAA certificates. It is a single unit with no dependencies, for Windows: [download the zip](https://github.com/facturear/facturear-delphi/archive/refs/tags/v0.1.0.zip) and add `src/Facturear.pas` to your project. Create a free test key at [facture.ar/app/api-keys](https://www.facture.ar/app/api-keys), set `FACTUREAR_API_KEY` and call `NewFacturear.Invoices.CreateAndWait(Datos)`. Retries reuse the same `Idempotency-Key`, so a network failure never issues the same invoice twice. Test keys run in ARCA homologation, free and without limits; production keys issue real vouchers. CI runs on Free Pascal only; it has not been compiled with Delphi yet.

## Más

- [Otros lenguajes](https://github.com/facturear)
- [Facturar desde Claude, ChatGPT o Cursor (MCP)](https://github.com/facturear/facturear-mcp)
- [Documentación](https://docs.facture.ar) y [OpenAPI](https://www.facture.ar/openapi.json)
- Ayuda: [facture.ar/soporte](https://www.facture.ar/soporte)

## Desarrollo

En Windows, con Python 3 y Free Pascal:

```bat
start python test\mock_server.py
start python test\raw_server.py 8766
cd test
fpc -Mdelphi FacturearTests.dpr
FacturearTests
```

Los dos servidores imitan la API y no emiten nada.

Qué probamos: los tests corren en cada cambio, en Windows Server, con Free Pascal 3.2.4 de 32 y 64 bits y con el de Lazarus 4.0 de 64 bits. Cubren los strings de 8 bits, como los de Delphi 7, y los de 16, como desde Delphi 2009.

Qué no: todavía no lo compilamos con ningún Delphi ni lo corrimos en Windows 7. Está escrito con la sintaxis de Delphi 7. Si algo falla en tu versión, [contanos](https://github.com/facturear/facturear-delphi/issues).

Licencia MIT.
