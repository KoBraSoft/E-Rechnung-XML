unit zugferd_xml;

{$mode objfpc}{$H+}{$modeswitch advancedrecords}


{
   Unit ZUGFeRD_xml, version from 2026-12-26

   Diese Pascal-Unit ist ein Hobby-Projekt und ist nicht nach dem ZUGFeRD-Standard zertifiziert.
   Diese Unit und der Autor stehen in keiner Verbindung zu FeRD (Forum elektronische Rechnung Deutschland).

   Die Nutzung dieser Pascal-Unit ist auch in proprietären, kommerziellen Programmen erlaubt.
   Dieser Quellcode wird gemäß der LGPL ohne jede Gewähr bereitgestellt.

   Diese Unit steht unter der LGPL (GNU Lesser General Public License) Version 3 oder höher.
   Anstelle einer Lizenztext-Datei siehe: https://www.gnu.org/licenses/lgpl-3.0.html

   Änderungs-Historie:
   - 27.12.2024  nur Entwurf, fehlerhaft
   - 2024-12-31  Erste Version, die mit mehreren Steuersätzen den Validator-Test bestanden hat.
   - 2025-01-04  Erweiterungen von Soner: 1.) Minimum_Profile  2.) Preise mit mehr als 2 Nachkommastellen.
   - 2026-12-26  Basic_Profile und Minimum_Profile entfernt; nur noch EN 16931 (COMFORT).
                 Zahlungsinformationen (BG-16, BG-17, BT-20) ergänzt.
                 NoProfile entfernt – TProfileType enthält nur noch EN16931_Profile.
}


interface


uses DOM, XMLWrite;


type
  TProfileType = (EN16931_Profile);  // EN 16931 = vollständiger europäischer Kerndatensatz


const ProfileIDs: Array[TProfileType] of String = (
       'urn:cen.eu:en16931:2017'    // EN 16931 (COMFORT)
       );


type

  TBusinessPartner = record  // for seller or customer, für Verkäufer oder Kunde
    Name:     String;
    LineOne:  String;  // e.g. Street, Straße
    LineTwo:  String;
    City:     String;
    Postcode: String;
    Country:  String;  // e.g. 'DE'

    VATID, TaxID: String;  // in seller record only!  either-or, entweder USt-ID oder Steuernummer
  end;



  TTaxType = record
    TaxRate:     Double;  // e.g. 19.0  = Steuersatz in Prozent
    TaxTypeCode: String;  // 'VAT' (value added tax), Mehrwertsteuer/Umsatzsteuer
    TaxCategory: String;  // 'S' = Standard tax rate    <ram:CategoryCode>  (BT-118)

    CalculatedAmount, BasisAmount: Double;  // tax summation
  end;
  PTaxType = ^TTaxType;



  TInvoiceHeader = record      // Rechnungskopf
    InvoiceNumber: String;     // Rechnungsnummer, Belegnummer, DocumentID
    IssueDate:     String;     // issue date in the format "YYYYMMDD"  // Ausstellungsdatum
    DocumentTypeCode: String;  // '380' = invoice, Rechnung
    Notes: Array of String;    // notes on the invoice, Anmerkungen zur Rechnung

    CurrencyID:   String;  // e.g. 'EUR'  // Währungskennzeichen
    DeliveryDate: String;  // Lieferdatum  // format "YYYYMMDD" e.g. '20241231'
    DueDate:      String;  // Fälligkeitsdatum

    // Zahlungsinformationen (BG-16, BG-17, BT-20)
    PaymentMeansCode: String;   // BT-81: '30'=Überweisung, '58'=SEPA-Überweisung, '59'=SEPA-Lastschrift
    PaymentMeansText: String;   // BT-82: Textliche Beschreibung, z.B. 'Überweisung'
    PayeeIBAN: String;          // BT-84: IBAN des Zahlungsempfängers
    PayeeBIC:  String;          // BT-86: BIC des Zahlungsempfängers
    PaymentTerms: String;       // BT-20: Zahlungsbedingungen als Freitext (inkl. Skonto-Hinweis)

    // Strukturierte Skonto-Angaben (optional, nur EXTENDED)
    SkontoDays:     Integer;    // Skonto-Tage
    SkontoPercent:  Double;     // Skonto-Prozent
    SkontoBaseDate: String;     // Basisdatum für Skonto-Berechnung (YYYYMMDD)

    TaxTypes: Array of TTaxType;
    function  makeTaxType(const TaxRate: Double; const TypeCode, Category: String; const addLineTotalNet:Double=0): Integer;
    procedure clearTaxAmounts();
  end;



  TLineItem = record      // <ram:IncludedSupplyChainTradeLineItem>
    LineID:      String;  // Positionsnummer
    GlobalID:    String;  // GTIN (Global Trade Item Number)  if available, falls vorhanden
    ProductName: String;

    Quantity:    Double;  // Menge
    UnitCode:    String;  // Mengeneinheit (e.g. "H87" for hours)
    NetSinglePrice: Double;  // Netto-Einzelpreis
    LineTotalNet:   Double;  // Summe der Zeile netto

    TaxIndex: Integer;  // array index +1 !   see InvoiceHeader.makeTaxType()
  end;
  PLineItem = ^TLineItem;
  TItemArray = Array of TLineItem;



  TMonetarySummation = record  // settlement amounts, Abrechnungsbeträge, Summen
    LineTotalAmount:      Double;  // Gesamtbetrag aller Positionen netto
    ChargeTotalAmount:    Double;  // Summe der Zuschläge
    AllowanceTotalAmount: Double;  // Summe der Nachlässe
    TaxBasisTotalAmount:  Double;  // Steuerbasis
    TaxTotalAmount:       Double;  // Steuerbetrag
    GrandTotalAmount:     Double;  // Gesamtsumme
    DuePayableAmount:     Double;  // Fälliger Betrag
  end;



  TAllData = record
    Seller:   TBusinessPartner;    // Verkäufer, Lieferant
    Customer: TBusinessPartner;    // Kunde, Käufer
    InvoiceHeader: TInvoiceHeader; // Rechnungskopf
    LineItems: TItemArray;         // Array mit Rechnungs-Posten
    Summation: TMonetarySummation; // Summen, Abrechnungsbeträge

    function createLineItem(): PLineItem;  // append new line item
  end;



  TZUGFeRD_XML = class
    private
      FDoc:  TXMLDocument;
      FRoot: TDOMElement;  // <rsm:CrossIndustryInvoice>
      FProfileType: TProfileType;

      // 3 top level elements, directly linked to root
      FNode1_rsm_ExchangedDocumentContext:    TDOMElement;
      FNode1_rsm_ExchangedDocument:           TDOMElement;
      FNode1_rsm_SupplyChainTradeTransaction: TDOMElement;

      procedure _append_ApplicableTradeTax(DestNode: TDOMElement; TaxType: PTaxType);
      procedure _set_SpecifiedTradeSettlementHeaderMonetarySummation(DestNode: TDOMElement; const sum: TMonetarySummation; const CurrencyID: String);

    public
      Data: TAllData;

      constructor Create;
      destructor  Destroy; override;

      property  ProfileType: TProfileType read FProfileType;

      function  appendNode(DestNode: TDOMElement; const Tag: DOMString): TDOMElement;
      function  makeNode  (DestNode: TDOMElement; const Tag: DOMString; const Content:String=''): TDOMElement;

      procedure addNodes_Profile(Prof: TProfileType);
      procedure addNodes_InvoiceHeader(const Header: TInvoiceHeader);
      procedure addNodes_TradeAgreement(const Seller, Customer: TBusinessPartner);
      procedure addNodes_DeliveryDate(const DeliveryDate: String);
      procedure addNodes_PaymentMeans(const h: TInvoiceHeader);
      procedure addNodes_PaymentTerms(const h: TInvoiceHeader);
      procedure addNodes_ApplicableHeaderTradeSettlement(const sum: TMonetarySummation; const h: TInvoiceHeader);
      procedure addNodes_LineItem(const Item: TLineItem; const InvoiceHeader: TInvoiceHeader);

      procedure applyAllData_createNodes(Prof: TProfileType; wantCalculateSummation: Boolean);

      function  generateXmlText(): String;
      function  saveToFile(const FileName: String): Boolean;
    end;



function ZUGFeRD_WM_saveFile(Dateiname:String): Boolean;


implementation


uses Classes, SysUtils;


var FormatSettingsUSA: TFormatSettings;


function formatDecimal(const Value: Double): String;
begin
  Result := FormatFloat('0.00', Value, FormatSettingsUSA);
end;


function formatDecimal_extPrecision(const Value: Double): String;
begin
  Result := FormatFloat('0.00##', Value, FormatSettingsUSA);
end;


procedure addLineTotal(const it: TLineItem; const InvoiceHeader: TInvoiceHeader; var sum: TMonetarySummation);
var
   TaxType: PTaxType;
begin
  sum.LineTotalAmount := sum.LineTotalAmount + it.LineTotalNet;

  TaxType := nil;
  if it.TaxIndex>0 then TaxType := @InvoiceHeader.TaxTypes[it.TaxIndex-1];

  if (TaxType<>nil) and (TaxType^.TaxRate<>0) then
    sum.TaxTotalAmount := sum.TaxTotalAmount + (it.LineTotalNet * TaxType^.TaxRate / 100);

  sum.TaxBasisTotalAmount := sum.LineTotalAmount - sum.AllowanceTotalAmount + sum.ChargeTotalAmount;
  sum.GrandTotalAmount := sum.TaxBasisTotalAmount + sum.TaxTotalAmount;
  sum.DuePayableAmount := sum.GrandTotalAmount;
end;



{ TAllData }

function TAllData.createLineItem(): PLineItem;
var
   i: Integer;
begin
  i := Length(LineItems);
  SetLength(LineItems, i+1);
  Result  := @LineItems[i];
  Result^ := Default(TLineItem);
end;



{ TInvoiceHeader }

function TInvoiceHeader.makeTaxType(const TaxRate: Double; const TypeCode, Category: String; const addLineTotalNet:Double=0): Integer;
var
   i: Integer;
   p, t: PTaxType;
begin
  Result := 0;
  t := nil;
  for i:=0 to Length(TaxTypes)-1 do
    begin
     p:=@TaxTypes[i];
     if (p^.TaxRate=TaxRate) and (p^.TaxTypeCode=TypeCode) and (p^.TaxCategory=Category) then begin t:=p; Result:=i+1; Break; end;
    end;

  if t=nil then
    begin
     i := Length(TaxTypes);
     Result := i+1;
     SetLength(TaxTypes,Result);
     t := @TaxTypes[i];
     t^ := Default(TTaxType);

     t^.TaxRate := TaxRate;
     t^.TaxTypeCode := TypeCode;
     t^.TaxCategory := Category;
    end;

  if addLineTotalNet<>0 then
    begin
     t^.BasisAmount := t^.BasisAmount + addLineTotalNet;
     t^.CalculatedAmount := t^.BasisAmount * TaxRate / 100;
    end;
end;


procedure TInvoiceHeader.clearTaxAmounts();
var i: Integer;
    t: PTaxType;
begin
  for i:=0 to Length(TaxTypes)-1 do
    begin
     t:=@TaxTypes[i];
     t^.BasisAmount := 0;
     t^.CalculatedAmount := 0;
    end;
end;



{ TZUGFeRD_XML }

constructor TZUGFeRD_XML.Create;
begin
  FDoc  := TXMLDocument.Create;
  FRoot := FDoc.CreateElement('rsm:CrossIndustryInvoice');
  FDoc.AppendChild(FRoot);

  // Namespaces
  FRoot.SetAttribute('xmlns:rsm', 'urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100');
  FRoot.SetAttribute('xmlns:ram', 'urn:un:unece:uncefact:data:standard:ReusableAggregateBusinessInformationEntity:100');
  FRoot.SetAttribute('xmlns:qdt', 'urn:un:unece:uncefact:data:standard:QualifiedDataType:100');
  FRoot.SetAttribute('xmlns:udt', 'urn:un:unece:uncefact:data:standard:UnqualifiedDataType:100');
  FRoot.SetAttribute('xmlns:xs', 'http://www.w3.org/2001/XMLSchema');

  // 3 top level elements
  FNode1_rsm_ExchangedDocumentContext    := makeNode(FRoot, 'rsm:ExchangedDocumentContext');
  FNode1_rsm_ExchangedDocument           := makeNode(FRoot, 'rsm:ExchangedDocument');
  FNode1_rsm_SupplyChainTradeTransaction := makeNode(FRoot, 'rsm:SupplyChainTradeTransaction');
end;



destructor TZUGFeRD_XML.Destroy;
begin
  FDoc.Free;
  inherited Destroy;
end;



function TZUGFeRD_XML.appendNode(DestNode: TDOMElement; const Tag: DOMString): TDOMElement;
begin
  Result := nil;
  try
    Result := FDoc.CreateElement(Tag);
    DestNode.AppendChild(Result);
  except
    FreeAndNIL(Result);
  end;
end;



function TZUGFeRD_XML.makeNode(DestNode: TDOMElement; const Tag: DOMString; const Content:String=''): TDOMElement;
begin
  try
    Result := DestNode.FindNode(Tag) as TDOMElement;
  except
    Result := nil;
  end;
  if Result<>nil then Exit;

  try
    Result := FDoc.CreateElement(Tag);
    if Content<>'' then Result.TextContent := UnicodeString(Content);
    DestNode.AppendChild(Result);
  except
    FreeAndNIL(Result);
  end;
end;



procedure TZUGFeRD_XML.addNodes_Profile(Prof: TProfileType);
var
   n: TDOMElement;
begin
  FProfileType := Prof;
  n := makeNode(FNode1_rsm_ExchangedDocumentContext, 'ram:GuidelineSpecifiedDocumentContextParameter');
  makeNode(n, 'ram:ID', ProfileIDs[Prof]);
end;



procedure TZUGFeRD_XML.addNodes_InvoiceHeader(const Header: TInvoiceHeader);
var
   NoteText: String;
   HeaderNode, NoteNode, DateTimeNode: TDOMElement;
begin
  HeaderNode := FNode1_rsm_ExchangedDocument;

  makeNode(HeaderNode, 'ram:ID', Header.InvoiceNumber);
  makeNode(HeaderNode, 'ram:TypeCode', Header.DocumentTypeCode);

  DateTimeNode := makeNode(HeaderNode, 'ram:IssueDateTime');
  makeNode(DateTimeNode, 'udt:DateTimeString', Header.IssueDate).SetAttribute('format','102');

  for NoteText in Header.Notes do
   begin
    NoteNode := appendNode(HeaderNode, 'ram:IncludedNote');
    makeNode(NoteNode, 'ram:Content', NoteText);
   end;
end;



procedure TZUGFeRD_XML.addNodes_LineItem(const Item: TLineItem; const InvoiceHeader: TInvoiceHeader);
var
   Tax: PTaxType;
   n, LineNode, SettlementNode: TDOMElement;
begin
  LineNode := appendNode(FNode1_rsm_SupplyChainTradeTransaction, 'ram:IncludedSupplyChainTradeLineItem');

  // line id
  n := makeNode(LineNode, 'ram:AssociatedDocumentLineDocument');
  makeNode(n, 'ram:LineID', Item.LineID);

  // product id and name
  n := makeNode(LineNode, 'ram:SpecifiedTradeProduct');
  if Item.GlobalID<>'' then makeNode(n, 'ram:GlobalID', Item.GlobalID).SetAttribute('schemeID','0160');
  makeNode(n, 'ram:Name', Item.ProductName);

  // price
  n := makeNode(LineNode, 'ram:SpecifiedLineTradeAgreement');
  n := makeNode(n, 'ram:NetPriceProductTradePrice');
  makeNode(n, 'ram:ChargeAmount', formatDecimal_extPrecision(Item.NetSinglePrice));

  // quantity
  n := makeNode(LineNode, 'ram:SpecifiedLineTradeDelivery');
  makeNode(n, 'ram:BilledQuantity', formatDecimal(Item.Quantity)).SetAttribute('unitCode',UnicodeString(Item.UnitCode));

  // settlement
  SettlementNode := makeNode(LineNode, 'ram:SpecifiedLineTradeSettlement');

  // tax
  Tax := nil;
  if Item.TaxIndex>0 then Tax := @InvoiceHeader.TaxTypes[Item.TaxIndex-1];
  if Tax<>nil then
    begin
     n := makeNode(SettlementNode, 'ram:ApplicableTradeTax');
     makeNode(n, 'ram:TypeCode', Tax^.TaxTypeCode);
     makeNode(n, 'ram:CategoryCode', Tax^.TaxCategory);
     makeNode(n, 'ram:RateApplicablePercent', formatDecimal(Tax^.TaxRate));
    end;

  // line total
  n := makeNode(SettlementNode, 'ram:SpecifiedTradeSettlementLineMonetarySummation');
  makeNode(n, 'ram:LineTotalAmount', formatDecimal(Item.LineTotalNet));
end;



procedure TZUGFeRD_XML.addNodes_TradeAgreement(const Seller, Customer: TBusinessPartner);
var
   n, AgreementNode, SellerNode, BuyerNode, AddressNode: TDOMElement;
begin
  AgreementNode := makeNode(FNode1_rsm_SupplyChainTradeTransaction, 'ram:ApplicableHeaderTradeAgreement');

  // seller
  SellerNode := makeNode(AgreementNode, 'ram:SellerTradeParty');
  makeNode(SellerNode, 'ram:Name', Seller.Name);

  AddressNode := makeNode(SellerNode, 'ram:PostalTradeAddress');
  makeNode(AddressNode, 'ram:PostcodeCode', Seller.Postcode);
  if Seller.LineOne<>'' then makeNode(AddressNode, 'ram:LineOne', Seller.LineOne);
  if Seller.LineTwo<>'' then makeNode(AddressNode, 'ram:LineTwo', Seller.LineTwo);
  makeNode(AddressNode, 'ram:CityName', Seller.City);
  makeNode(AddressNode, 'ram:CountryID', Seller.Country);

  if Seller.VATID<>'' then
   begin
    n := appendNode(SellerNode, 'ram:SpecifiedTaxRegistration');
    makeNode(n, 'ram:ID', Seller.VATID).SetAttribute('schemeID','VA');
   end;

  if Seller.TaxID<>'' then
   begin
    n := appendNode(SellerNode, 'ram:SpecifiedTaxRegistration');
    makeNode(n, 'ram:ID', Seller.TaxID).SetAttribute('schemeID','FC');
   end;

  // buyer
  BuyerNode := makeNode(AgreementNode, 'ram:BuyerTradeParty');
  makeNode(BuyerNode, 'ram:Name', Customer.Name);

  AddressNode := makeNode(BuyerNode, 'ram:PostalTradeAddress');
  makeNode(AddressNode, 'ram:PostcodeCode', Customer.Postcode);
  if Customer.LineOne<>'' then makeNode(AddressNode, 'ram:LineOne', Customer.LineOne);
  if Customer.LineTwo<>'' then makeNode(AddressNode, 'ram:LineTwo', Customer.LineTwo);
  makeNode(AddressNode, 'ram:CityName', Customer.City);
  makeNode(AddressNode, 'ram:CountryID', Customer.Country);
end;



procedure TZUGFeRD_XML.addNodes_DeliveryDate(const DeliveryDate: String);
var
   n: TDOMElement;
begin
  n := makeNode(FNode1_rsm_SupplyChainTradeTransaction, 'ram:ApplicableHeaderTradeDelivery');

  if DeliveryDate<>'' then
    begin
     n := makeNode(n, 'ram:ActualDeliverySupplyChainEvent');
     n := makeNode(n, 'ram:OccurrenceDateTime');
     makeNode(n, 'udt:DateTimeString', DeliveryDate).SetAttribute('format', '102');
    end;
end;



procedure TZUGFeRD_XML.addNodes_PaymentMeans(const h: TInvoiceHeader);
var
   MeansNode, AccountNode, BankNode: TDOMElement;
begin
  if (h.PaymentMeansCode = '') and (h.PayeeIBAN = '') then Exit;

  MeansNode := makeNode(FNode1_rsm_SupplyChainTradeTransaction,
                        'ram:SpecifiedTradeSettlementPaymentMeans');

  // BT-81: Zahlungsart-Code (Pflicht, sobald Zahlungsinformationen vorhanden)
  if h.PaymentMeansCode <> '' then
    makeNode(MeansNode, 'ram:TypeCode', h.PaymentMeansCode);

  // BT-82: Zahlungsart als Text (optional)
  if h.PaymentMeansText <> '' then
    makeNode(MeansNode, 'ram:Information', h.PaymentMeansText);

  // BG-17: Zahlungskonto des Empfängers
  if h.PayeeIBAN <> '' then
  begin
    AccountNode := makeNode(MeansNode, 'ram:PayeePartyCreditorFinancialAccount');
    makeNode(AccountNode, 'ram:IBANID', h.PayeeIBAN);
  end;

  // BT-86: Bank des Empfängers
  if h.PayeeBIC <> '' then
  begin
    BankNode := makeNode(MeansNode, 'ram:PayeeSpecifiedCreditorFinancialInstitution');
    makeNode(BankNode, 'ram:BICID', h.PayeeBIC);
  end;
end;



procedure TZUGFeRD_XML.addNodes_PaymentTerms(const h: TInvoiceHeader);
var
   n, TermsNode, DiscountNode: TDOMElement;
begin
  if (h.PaymentTerms = '') and (h.DueDate = '') then Exit;

  TermsNode := makeNode(FNode1_rsm_SupplyChainTradeTransaction,
                        'ram:SpecifiedTradePaymentTerms');

  // BT-20: Zahlungsbedingungen als Freitext
  if h.PaymentTerms <> '' then
    makeNode(TermsNode, 'ram:Description', h.PaymentTerms);

  // BT-9: Fälligkeitsdatum
  if h.DueDate <> '' then
  begin
    n := makeNode(TermsNode, 'ram:DueDateDateTime');
    makeNode(n, 'udt:DateTimeString', h.DueDate).SetAttribute('format', '102');
  end;

  // Strukturiertes Skonto (nur EXTENDED)
  if (h.SkontoDays > 0) and (h.SkontoPercent > 0) then
  begin
    DiscountNode := makeNode(TermsNode, 'ram:ApplicableTradePaymentDiscountTerms');
    if h.SkontoBaseDate <> '' then
    begin
      n := makeNode(DiscountNode, 'ram:BasisDateTime');
      makeNode(n, 'udt:DateTimeString', h.SkontoBaseDate).SetAttribute('format', '102');
    end;
    makeNode(DiscountNode, 'ram:BasisPeriodMeasure', IntToStr(h.SkontoDays))
      .SetAttribute('unitCode', 'DAY');
    makeNode(DiscountNode, 'ram:CalculationPercent', formatDecimal(h.SkontoPercent));
  end;
end;



procedure TZUGFeRD_XML._append_ApplicableTradeTax(DestNode: TDOMElement; TaxType: PTaxType);
var
   TaxNode: TDOMElement;
begin
  if TaxType=nil then Exit;
  TaxNode := appendNode(DestNode, 'ram:ApplicableTradeTax');
  makeNode(TaxNode, 'ram:CalculatedAmount', formatDecimal(TaxType^.CalculatedAmount));
  makeNode(TaxNode, 'ram:TypeCode', TaxType^.TaxTypeCode);
  makeNode(TaxNode, 'ram:BasisAmount', formatDecimal(TaxType^.BasisAmount));
  makeNode(TaxNode, 'ram:CategoryCode', TaxType^.TaxCategory);
  makeNode(TaxNode, 'ram:RateApplicablePercent', formatDecimal(TaxType^.TaxRate));
end;



procedure TZUGFeRD_XML._set_SpecifiedTradeSettlementHeaderMonetarySummation(DestNode: TDOMElement; const sum: TMonetarySummation; const CurrencyID: String);
var
   n: TDOMElement;
begin
  n := makeNode(DestNode, 'ram:SpecifiedTradeSettlementHeaderMonetarySummation');

  makeNode(n, 'ram:LineTotalAmount',   formatDecimal(sum.LineTotalAmount));
  makeNode(n, 'ram:ChargeTotalAmount', formatDecimal(sum.ChargeTotalAmount));
  makeNode(n, 'ram:AllowanceTotalAmount', formatDecimal(sum.AllowanceTotalAmount));

  makeNode(n, 'ram:TaxBasisTotalAmount',  formatDecimal(sum.TaxBasisTotalAmount));
  makeNode(n, 'ram:TaxTotalAmount',   formatDecimal(sum.TaxTotalAmount)) .SetAttribute('currencyID', UnicodeString(CurrencyID));
  makeNode(n, 'ram:GrandTotalAmount', formatDecimal(sum.GrandTotalAmount));
  makeNode(n, 'ram:DuePayableAmount', formatDecimal(sum.DuePayableAmount));
end;



procedure TZUGFeRD_XML.addNodes_ApplicableHeaderTradeSettlement(const sum: TMonetarySummation; const h: TInvoiceHeader);
var
   i: Integer;
   SettlementNode: TDOMElement;
begin
  SettlementNode := makeNode(FNode1_rsm_SupplyChainTradeTransaction, 'ram:ApplicableHeaderTradeSettlement');
  makeNode(SettlementNode, 'ram:InvoiceCurrencyCode', h.CurrencyID);

  // Zahlungsart (muss nach InvoiceCurrencyCode, vor ApplicableTradeTax stehen)
  addNodes_PaymentMeans(h);

  // Steuerarten
  for i:=0 to Length(h.TaxTypes)-1 do
    _append_ApplicableTradeTax(SettlementNode, @h.TaxTypes[i]);

  // Zahlungsbedingungen (enthält DueDate, Description und ggf. Skonto)
  addNodes_PaymentTerms(h);

  // Summen
  _set_SpecifiedTradeSettlementHeaderMonetarySummation(SettlementNode, sum, h.CurrencyID);
end;



procedure TZUGFeRD_XML.applyAllData_createNodes(Prof: TProfileType; wantCalculateSummation: Boolean);
var
   i: Integer;
begin
  addNodes_Profile(Prof);

  addNodes_InvoiceHeader( Data.InvoiceHeader );

  if wantCalculateSummation then Data.Summation := Default(TMonetarySummation);
  for i:=0 to Length(Data.LineItems)-1 do
    begin
     addNodes_LineItem(Data.LineItems[i], Data.InvoiceHeader);
     if wantCalculateSummation then addLineTotal(Data.LineItems[i], Data.InvoiceHeader, {var}Data.Summation);
    end;

  addNodes_TradeAgreement( Data.Seller, Data.Customer );

  addNodes_DeliveryDate( Data.InvoiceHeader.DeliveryDate );

  addNodes_ApplicableHeaderTradeSettlement( Data.Summation, Data.InvoiceHeader);
end;



function TZUGFeRD_XML.generateXmlText(): String;
var
  Stream: TStringStream;
begin
  Stream := TStringStream.Create('');
  try
    WriteXMLFile(FDoc, Stream);
    Result := Stream.DataString;
  finally
    Stream.Free;
  end;
end;



function TZUGFeRD_XML.saveToFile(const FileName: String): Boolean;
var
  fs: TFileStream;
begin
  Result := false;
  fs := nil;
  try
    try
      fs := TFileStream.Create(FileName, fmCreate);
      WriteXMLFile(FDoc, fs);
      Result := true;
    except
      Result := false;
    end;
  finally
    fs.Free;
  end;
end;



{
  Unit Codes   (Mengeneinheiten)

  C62	Generic: Pieces, Stück
  H87	Time:    Hours
  KGM	Weight:  Kilograms
  LTR	Volume:  Liters
  MTR	Length:  Meters
  DAY	Days
  WEE	Weeks
  MON   Months
  MTQ	Volume: Cubic Meters, Kubikmeter
  E48	Packaging Unit, Verpackungseinheit
}


{
  <ram:CategoryCode>  (BT-118)

  5305 Duty/tax/fee category, coded
  A      Mixed tax rate
  B      Transferred (VAT)
  E      Exempt from tax
  G      Free export item, tax not charged
  H      Higher rate
  O      Services outside scope of tax
  S      Standard rate
  Z      Zero rated goods
}


procedure setExampleData(var Data: TAllData);
var
   Item: PLineItem;
begin
  Data.Summation := Default(TMonetarySummation);
  Data.InvoiceHeader.TaxTypes := nil;

  with Data.Seller do
    begin
     Name:='Lieferant GmbH';
     LineOne:='Lieferantenstraße 20';
     City:='München';
     Postcode:='80333';
     Country:='DE';

     VATID := 'DE123456789';
     TaxID := '201/113/40209';
    end;


  with Data.Customer do
    begin
     Name:='Kunden AG Mitte';
     LineOne:='Hans Muster';
     LineTwo:='Kundenstraße 15';
     City:='Frankfurt';
     Postcode:='69876';
     Country:='DE';
    end;


  with Data.InvoiceHeader do
   begin
    CurrencyID := 'EUR';

    InvoiceNumber  := '471102';
    DocumentTypeCode  := '380';
    IssueDate    := '20241115';
    DeliveryDate := '20241114';
    DueDate      := '20241215';

    // Zahlungsinformationen
    PaymentMeansCode := '58';           // SEPA-Überweisung
    PaymentMeansText := 'SEPA-Überweisung';
    PayeeIBAN := 'DE89370400440532013000';
    PayeeBIC  := 'COBADEFFXXX';
    PaymentTerms := 'Zahlbar innerhalb 30 Tagen netto bis 15.12.2024, ' +
                    '3% Skonto innerhalb 10 Tagen bis 25.11.2024.';
    SkontoDays    := 10;
    SkontoPercent := 3.0;
    SkontoBaseDate := '20241115';

    Notes := [
    'Rechnung gemäß Bestellung vom 01.11.2024.',

    'Lieferant GmbH' +sLineBreak+
    'Lieferantenstraße 20' +sLineBreak+
    '80333 München' +sLineBreak+
    'Deutschland' +sLineBreak+
    'Geschäftsführer: Hans Muster' +sLineBreak+
    'Handelsregisternummer: H A 123',

    'Unsere GLN: 4000001123452' +sLineBreak+
    'Ihre GLN: 4000001987658' +sLineBreak+
    'Ihre Kundennummer: GE2020211' +sLineBreak+
    'USt-ID: DE1234567' +sLineBreak+
    'Steuernummer: 300/300/300' +sLineBreak+
     sLineBreak + 'Zahlbar innerhalb 30 Tagen netto bis 25.12.2024, 3% Skonto innerhalb 10 Tagen bis 25.11.2024.'
    ];
   end;


  // line items
  Item := Data.createLineItem();
  with Item^ do
    begin
     LineID := IntToStr(Length(Data.LineItems));
     GlobalID    := '4012345001235';
     ProductName := 'Trennblätter A4' +sLineBreak+ 'GTIN: 4012345001235' +sLineBreak+ 'Art.-Nr.: TB1100A4';
     Quantity    := 20.0;
     UnitCode    := 'C62';
     NetSinglePrice := 9.90;
     LineTotalNet := Quantity * NetSinglePrice;
     TaxIndex := Data.InvoiceHeader.makeTaxType(19.0, 'VAT', 'S', LineTotalNet);
    end;


  Item := Data.createLineItem();
  with Item^ do
    begin
     LineID := IntToStr(Length(Data.LineItems));
     ProductName := 'Sport-Almanach 1950 - 2000';
     Quantity    := 1;
     UnitCode    := 'C62';
     NetSinglePrice := 50;
     LineTotalNet := Quantity * NetSinglePrice;
     TaxIndex := Data.InvoiceHeader.makeTaxType(7.0, 'VAT', 'S', LineTotalNet);
    end;


  Item := Data.createLineItem();
  with Item^ do
    begin
     LineID := IntToStr(Length(Data.LineItems));
     ProductName := 'Famoses Zartgemüse aus der Dose';
     Quantity    := 1;
     UnitCode    := 'E48';
     NetSinglePrice := 1.60;
     LineTotalNet := Quantity * NetSinglePrice;
     TaxIndex := Data.InvoiceHeader.makeTaxType(7.0, 'VAT', 'S', LineTotalNet);
    end;


  Item := Data.createLineItem();
  with Item^ do
    begin
     LineID := IntToStr(Length(Data.LineItems));
     ProductName := 'Wohnungskaltmiete';
     Quantity    := 1;
     UnitCode    := 'MON';
     NetSinglePrice := 500.00;
     LineTotalNet := Quantity * NetSinglePrice;
     TaxIndex := Data.InvoiceHeader.makeTaxType(0, 'VAT', 'Z', LineTotalNet);
    end;


  Item := Data.createLineItem();
  with Item^ do
    begin
     LineID := IntToStr(Length(Data.LineItems));
     ProductName := 'Blumenarrangement';
     Quantity    := 2;
     UnitCode    := 'C62';
     NetSinglePrice := 50.00;
     LineTotalNet := Quantity * NetSinglePrice;
     TaxIndex := Data.InvoiceHeader.makeTaxType(19.0, 'VAT', 'S', LineTotalNet);
    end;
end;



function ZUGFeRD_WM_saveFile(Dateiname:String): Boolean;
var
   Invoice: TZUGFeRD_XML;
begin
  Result := false;
  Invoice := nil;
  try
    Invoice := TZUGFeRD_XML.Create;

    setExampleData( {var}Invoice.Data );

    Invoice.applyAllData_createNodes(EN16931_Profile, true);

    Result := Invoice.saveToFile( ExtractFilePath(ParamStr(0))+'Invoice_ZUGFeRD_Example.xml' );

  finally
    Invoice.Free;
  end;
end;



initialization
  FormatSettingsUSA := SysUtils.DefaultFormatSettings;
  FormatSettingsUSA.ThousandSeparator := ',';
  FormatSettingsUSA.DecimalSeparator  := '.';
end.