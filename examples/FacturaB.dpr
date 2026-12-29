{ Una Factura B a un DNI, con el IVA discriminado, y todos los errores posibles. }
program FacturaB;

{$APPTYPE CONSOLE}

uses
  SysUtils,
  Facturear in '..\src\Facturear.pas';

const
  PEDIDO = 1234;

var
  Api: IFacturear;
  Datos: IFacturearCreateInvoice;
  Factura: TFacturearInvoice;
begin
  ExitCode := 1;
  try
    Api := NewFacturear;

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

    Factura := Api.Invoices.CreateAndWait(Datos, 'pedido-' + IntToStr(PEDIDO));
    SaveBytes(Api.Invoices.Pdf(Factura.Id), 'factura.pdf');
    WriteLn('Factura ', Factura.VoucherNumber, ', CAE ', CaeOf(Factura).Cae);
    ExitCode := 0;
  except
    on E: EFacturearRejected do
      WriteLn('ARCA la rechazo: ', E.Message);
    on E: EFacturearBatchTimeout do
      WriteLn('ARCA todavia no respondio. No la emitas de nuevo, segui el lote ', E.BatchId);
    on E: EFacturearConnection do
    begin
      WriteLn(E.Message);
      WriteLn('Reintenta con la clave ', E.IdempotencyKey);
    end;
    on E: EFacturearApi do
      WriteLn(E.Code, ': ', E.Message, ' ', E.Resolution);
    on E: EFacturear do
      WriteLn(E.Message);
  end;
end.
