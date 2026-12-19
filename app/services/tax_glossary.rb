# Shared by the chat and reports. Explaining a term never changes the calculation.
module TaxGlossary
  TERMS = [
    ["Base anual actualizada", /base anual|renta anual actualizada|base actualizada|reajuste|reajust(?:e|ad[oa]s?)|ipc/,
      "Es el total de los ingresos que entran al cálculo del año, ajustado a pesos de diciembre cuando corresponde. No es el impuesto ni lo que recibiste en tu cuenta."],
    ["Base tributable", /base tributable|base imponible|renta imponible/,
      "Es la parte de tus ingresos sobre la que se calcula el impuesto. No siempre coincide con tu sueldo bruto, la base para cotizaciones ni el sueldo líquido."],
    ["Retención nominal", /retencion nominal|retencion anual nominal|retencion nominal total|pesos nominales|monto nominal|base nominal|renta nominal/,
      "Es el monto tal como se registró, sin ajustarlo a pesos de diciembre. Si el reporte lo llama estimado, no confirma que se haya descontado."],
    ["Retención", /reten(?:cion(?:es)?|ido|ida)|impuesto unico|i[u]sc/,
      "Es un monto de impuesto descontado antes del cálculo anual, por ejemplo, en tu liquidación. En este reporte, la retención informada viene de tus datos y la estimada es una proyección, no un descuento confirmado."],
    ["Crédito", /creditos?/,
      "Es un monto que, cuando corresponde, se resta del impuesto calculado. No es un ingreso. Para una inversión, usa el crédito indicado en el certificado, si lo hay."],
    ["Año tributario", /ano tributario/,
      "Es el año en que se declaran los ingresos del año anterior. Por ejemplo, el año tributario 2027 corresponde a ingresos de 2026."],
    ["IGC", /\bigc\b|global complementario/,
      "Significa Impuesto Global Complementario. Es un impuesto anual que reúne los ingresos gravados que corresponde declarar en Chile."],
    ["Monto afecto", /afect[oa]s?|exent[oa]s?/,
      "Afecto quiere decir que ese monto entra al cálculo del impuesto indicado. Si tu certificado distingue monto afecto y exento, no uses el total de la venta ni el saldo de la inversión como monto afecto."],
    ["Dividendo", /dividendos?/,
      "Es dinero que una empresa distribuye a quienes tienen sus acciones. Para este cálculo importa lo que figura en tu certificado tributario."],
    ["Mayor valor", /mayor valor|ganancia de capital/,
      "Es la ganancia de una venta, no todo el dinero que recibiste. En el cálculo ingresa el monto afecto informado en el certificado, si corresponde."],
    ["Interés bancario", /interes(?:es)?(?: bancarios?)?/,
      "Es lo que te pagó el banco por tus ahorros o depósitos, no el dinero que depositaste. Usa el monto que figura en tu certificado tributario."],
    ["Sueldo líquido", /sueldo liquido|sueldo bruto|sueldo imponible|imponible previsional|cotizaciones/,
      "Bruto es el sueldo antes de descuentos; líquido es lo que recibes después. La base previsional sirve para las cotizaciones y la base tributable para el impuesto; pueden ser distintas."],
    ["Proyección", /proyeccion|supuestos|proyectado/,
      "Es una estimación con los datos que ingresaste y lo que la app supone para los meses sin información. No confirma cuánto pagarás ni si habrá devolución."],
    ["Saldo estimado", /saldo|devolucion|impuesto estimado/,
      "Es la diferencia estimada entre el impuesto calculado y lo que ya se descontó o puedes usar como crédito. Puede quedar un monto por pagar o a favor; no es una liquidación del SII."]
  ].freeze

  QUESTION = /\A(?:que (?:es|son|significa|quiere decir|se entiende por)|cual es (?:la definicion|el significado|la diferencia)|(?:me (?:puedes )?)?explica(?:me)?|define|definicion de|como se define|diferencia entre)\b/

  def self.answer(text)
    return unless QUESTION.match?(text)

    matches = TERMS.select { |_, pattern, _| pattern.match?(text) }
    return if matches.empty?

    matches.first(2).map { |label, _, definition| "#{label}: #{definition}" }.join("\n\n")
  end
end
