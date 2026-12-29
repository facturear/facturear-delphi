{ Un webhook como programa CGI: lo ejecuta IIS o Apache por cada aviso. En WebBroker, Horse o
  Indy es igual: pasale a RecibirAviso los bytes del cuerpo y el header Facturear-Signature. }
program Webhook;

{$APPTYPE CONSOLE}

uses
  Windows, SysUtils,
  Facturear in '..\src\Facturear.pas';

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

{ Lo que mando el servidor web por la entrada estandar. }
function LeerCuerpo: TFacturearBytes;
var
  Leidos, Total: Integer;
begin
  SetLength(Result, StrToIntDef(SysUtils.GetEnvironmentVariable('CONTENT_LENGTH'), 0));
  Total := 0;
  while Total < Length(Result) do
  begin
    Leidos := FileRead(GetStdHandle(STD_INPUT_HANDLE), Result[Total], Length(Result) - Total);
    if Leidos <= 0 then
      Break;
    Inc(Total, Leidos);
  end;
  SetLength(Result, Total);
end;

begin
  WriteLn('Status: ', RecibirAviso(LeerCuerpo, SysUtils.GetEnvironmentVariable('HTTP_FACTUREAR_SIGNATURE')));
  WriteLn;
end.
