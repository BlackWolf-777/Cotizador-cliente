// XML de la factura electrónica en formato UBL 2.1 (estándar SUNAT, catálogos 01, 05, 06, 07, 51).
// Es el "paquete" que se envía a SUNAT. En producción, la app de TI lo firma con el certificado digital de la empresa
// y lo envía al OSE/SUNAT; este sistema solo lo arma con los datos de la liquidación.
export const EMISOR = {
  ruc: '20999999990', razon: 'DEPOSITO TEMPORAL DEMO S.A.C.', direccion: 'AV. DEL PUERTO 100', ubigeo: '070101',
  distrito: 'CALLAO', provincia: 'CALLAO', departamento: 'CALLAO',
  lugar: 'AV. DEL PUERTO 100, CALLAO-CALLAO-CALLAO',
};
const esc = (s) => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const m2 = (n) => Number(n).toFixed(2);

// f: { numero:'F001-00000001', fecha, vence, moneda, cliente:{ruc, razon}, lineas:[{codigo, descripcion, cantidad, valor_unitario, valor_venta, igv}], neto, igv, total, leyenda, referencias }
export function facturaUBL(f) {
  const lineas = f.lineas.map((x, i) => `
  <cac:InvoiceLine>
    <cbc:ID>${i + 1}</cbc:ID>
    <cbc:InvoicedQuantity unitCode="ZZ">${Number(x.cantidad).toFixed(5)}</cbc:InvoicedQuantity>
    <cbc:LineExtensionAmount currencyID="${f.moneda}">${m2(x.valor_venta)}</cbc:LineExtensionAmount>
    <cac:PricingReference><cac:AlternativeConditionPrice>
      <cbc:PriceAmount currencyID="${f.moneda}">${(Number(x.valor_unitario) * (1 + f.tasa)).toFixed(5)}</cbc:PriceAmount>
      <cbc:PriceTypeCode>01</cbc:PriceTypeCode>
    </cac:AlternativeConditionPrice></cac:PricingReference>
    <cac:TaxTotal>
      <cbc:TaxAmount currencyID="${f.moneda}">${m2(x.igv)}</cbc:TaxAmount>
      <cac:TaxSubtotal>
        <cbc:TaxableAmount currencyID="${f.moneda}">${m2(x.valor_venta)}</cbc:TaxableAmount>
        <cbc:TaxAmount currencyID="${f.moneda}">${m2(x.igv)}</cbc:TaxAmount>
        <cac:TaxCategory>
          <cbc:Percent>${(f.tasa * 100).toFixed(2)}</cbc:Percent>
          <cbc:TaxExemptionReasonCode>10</cbc:TaxExemptionReasonCode>
          <cac:TaxScheme><cbc:ID>1000</cbc:ID><cbc:Name>IGV</cbc:Name><cbc:TaxTypeCode>VAT</cbc:TaxTypeCode></cac:TaxScheme>
        </cac:TaxCategory>
      </cac:TaxSubtotal>
    </cac:TaxTotal>
    <cac:Item>
      <cbc:Description>${esc(x.descripcion)}</cbc:Description>
      <cac:SellersItemIdentification><cbc:ID>${esc(x.codigo ?? '')}</cbc:ID></cac:SellersItemIdentification>
    </cac:Item>
    <cac:Price><cbc:PriceAmount currencyID="${f.moneda}">${Number(x.valor_unitario).toFixed(5)}</cbc:PriceAmount></cac:Price>
  </cac:InvoiceLine>`).join('');

  return `<?xml version="1.0" encoding="UTF-8"?>
<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2"
  xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2"
  xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2"
  xmlns:ds="http://www.w3.org/2000/09/xmldsig#"
  xmlns:ext="urn:oasis:names:specification:ubl:schema:xsd:CommonExtensionComponents-2">
  <ext:UBLExtensions><ext:UBLExtension><ext:ExtensionContent>
    <!-- Aquí va la firma digital (ds:Signature) que agrega la app de TI con el certificado de la empresa -->
  </ext:ExtensionContent></ext:UBLExtension></ext:UBLExtensions>
  <cbc:UBLVersionID>2.1</cbc:UBLVersionID>
  <cbc:CustomizationID>2.0</cbc:CustomizationID>
  <cbc:ID>${esc(f.numero)}</cbc:ID>
  <cbc:IssueDate>${f.fecha}</cbc:IssueDate>
  <cbc:DueDate>${f.vence}</cbc:DueDate>
  <cbc:InvoiceTypeCode listID="0101">01</cbc:InvoiceTypeCode>
  <cbc:Note languageLocaleID="1000">${esc(f.leyenda)}</cbc:Note>
  ${(f.referencias || []).map((r) => `<cbc:Note>${esc(r)}</cbc:Note>`).join('\n  ')}
  <cbc:DocumentCurrencyCode>${f.moneda}</cbc:DocumentCurrencyCode>
  <cbc:LineCountNumeric>${f.lineas.length}</cbc:LineCountNumeric>
  <cac:Signature>
    <cbc:ID>${EMISOR.ruc}</cbc:ID>
    <cac:SignatoryParty><cac:PartyIdentification><cbc:ID>${EMISOR.ruc}</cbc:ID></cac:PartyIdentification>
      <cac:PartyName><cbc:Name>${esc(EMISOR.razon)}</cbc:Name></cac:PartyName></cac:SignatoryParty>
    <cac:DigitalSignatureAttachment><cac:ExternalReference><cbc:URI>#SignatureEmisor</cbc:URI></cac:ExternalReference></cac:DigitalSignatureAttachment>
  </cac:Signature>
  <cac:AccountingSupplierParty><cac:Party>
    <cac:PartyIdentification><cbc:ID schemeID="6">${EMISOR.ruc}</cbc:ID></cac:PartyIdentification>
    <cac:PartyLegalEntity>
      <cbc:RegistrationName>${esc(EMISOR.razon)}</cbc:RegistrationName>
      <cac:RegistrationAddress>
        <cbc:ID>${EMISOR.ubigeo}</cbc:ID><cbc:AddressTypeCode>0000</cbc:AddressTypeCode>
        <cbc:CityName>${EMISOR.provincia}</cbc:CityName><cbc:CountrySubentity>${EMISOR.departamento}</cbc:CountrySubentity><cbc:District>${EMISOR.distrito}</cbc:District>
        <cac:AddressLine><cbc:Line>${esc(EMISOR.direccion)}</cbc:Line></cac:AddressLine>
        <cac:Country><cbc:IdentificationCode>PE</cbc:IdentificationCode></cac:Country>
      </cac:RegistrationAddress>
    </cac:PartyLegalEntity>
  </cac:Party></cac:AccountingSupplierParty>
  <cac:AccountingCustomerParty><cac:Party>
    <cac:PartyIdentification><cbc:ID schemeID="6">${esc(f.cliente.ruc ?? '')}</cbc:ID></cac:PartyIdentification>
    <cac:PartyLegalEntity><cbc:RegistrationName>${esc(f.cliente.razon)}</cbc:RegistrationName></cac:PartyLegalEntity>
  </cac:Party></cac:AccountingCustomerParty>
  <cac:PaymentTerms><cbc:ID>FormaPago</cbc:ID><cbc:PaymentMeansID>Credito</cbc:PaymentMeansID><cbc:Amount currencyID="${f.moneda}">${m2(f.total)}</cbc:Amount></cac:PaymentTerms>
  <cac:PaymentTerms><cbc:ID>FormaPago</cbc:ID><cbc:PaymentMeansID>Cuota001</cbc:PaymentMeansID><cbc:Amount currencyID="${f.moneda}">${m2(f.total)}</cbc:Amount><cbc:PaymentDueDate>${f.vence}</cbc:PaymentDueDate></cac:PaymentTerms>
  <cac:TaxTotal>
    <cbc:TaxAmount currencyID="${f.moneda}">${m2(f.igv)}</cbc:TaxAmount>
    <cac:TaxSubtotal>
      <cbc:TaxableAmount currencyID="${f.moneda}">${m2(f.neto)}</cbc:TaxableAmount>
      <cbc:TaxAmount currencyID="${f.moneda}">${m2(f.igv)}</cbc:TaxAmount>
      <cac:TaxCategory><cac:TaxScheme><cbc:ID>1000</cbc:ID><cbc:Name>IGV</cbc:Name><cbc:TaxTypeCode>VAT</cbc:TaxTypeCode></cac:TaxScheme></cac:TaxCategory>
    </cac:TaxSubtotal>
  </cac:TaxTotal>
  <cac:LegalMonetaryTotal>
    <cbc:LineExtensionAmount currencyID="${f.moneda}">${m2(f.neto)}</cbc:LineExtensionAmount>
    <cbc:TaxInclusiveAmount currencyID="${f.moneda}">${m2(f.total)}</cbc:TaxInclusiveAmount>
    <cbc:PayableAmount currencyID="${f.moneda}">${m2(f.total)}</cbc:PayableAmount>
  </cac:LegalMonetaryTotal>${lineas}
</Invoice>
`;
}
