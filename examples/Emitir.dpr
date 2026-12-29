program Emitir;

{$APPTYPE CONSOLE}

uses
  SysUtils,
  Facturear in '..\src\Facturear.pas';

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
