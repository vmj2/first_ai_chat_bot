# Demo seeds run in production only when DEMO_SEEDS=true
if Rails.env.production? && ENV["DEMO_SEEDS"] != "true"
  puts "Demo seeds are off in production. Run with DEMO_SEEDS=true to load them."
  return
end

DISCLAIMER = "Recuerda que es una estimación con la tabla del SII y no reemplaza tu declaración."

def seed_user(email)
  User.find_or_create_by!(email: email) do |user|
    user.password = "123456"
  end
end

def seed_year(user, employers:)
  rows = employers.map { |row| row.transform_keys(&:to_s) }

  income = rows.sum { |row| row["income"] }
  withheld = rows.sum { |row| row["withheld"] }

  inputs = user.inputs.where(
    tax_year: TaxCalculator::TAX_YEAR,
    employer_count: rows.size,
    has_other_income: false,
    annual_taxable_income_clp: income,
    annual_tax_withheld_clp: withheld
  )

  input = inputs.find { |record| record.monthly_payroll == rows }

  # Reuse records created by the previous version of the seeds
  input ||= inputs.find_by(monthly_payroll: nil)
  input ||= inputs.new

  input.employers = rows

  if input.new_record? || input.outputs.empty?
    unless GenerateTaxReport.call(input)
      raise ActiveRecord::RecordInvalid.new(input)
    end
  else
    input.save! if input.changed?
  end

  input
end

def seed_chat(user, title, conversation, input: nil, draft: {})
  if input.present?
    chat = input.chats.find_or_create_by!(
      user: user,
      title: title
    )
  else
    chat = user.chats.find_or_create_by!(title: title) do |record|
      record.report_draft = draft
    end
  end

  conversation.each do |question, answer|
    chat.messages.find_or_create_by!(
      role: "user",
      content: question
    )

    chat.messages.find_or_create_by!(
      role: "assistant",
      content: answer
    )
  end

  chat
end

ActiveRecord::Base.transaction do
  puts "Creating demo users and tax reports..."

  # Ana - Tax exempt

  ana = seed_user("ana@demo.cl")

  input = seed_year(ana, employers: [
    { income: 10_000_000, withheld: 0 }
  ])

  seed_chat(ana, "¿Tengo que declarar?", [
    ["¿Tengo que declarar?",
     "Tu renta anual de $10.000.000 está bajo 13,5 UTA ($11.265.804), así que estás en el tramo exento. La obligación de declarar depende también de tus otras circunstancias tributarias."],
    ["¿Qué es la UTA?",
     "Es la Unidad Tributaria Anual: la UTM de diciembre multiplicada por 12. El SII la usa para definir los tramos del impuesto."],
    ["¿Y si el próximo año gano más?",
     "Pagarías 4% solo sobre la parte que supere el límite exento, mientras permanezcas en ese tramo. #{DISCLAIMER}"]
  ], input: input)

  # Bruno - No outstanding balance

  bruno = seed_user("bruno@demo.cl")

  input = seed_year(bruno, employers: [
    { income: 20_000_000, withheld: 349_368 }
  ])

  seed_chat(bruno, "¿Por qué me sale cero?", [
    ["¿Por qué me sale cero?",
     "En este ejemplo, el impuesto que te retuvieron durante el año coincide con el impuesto anual calculado."],
    ["¿En qué tramo estoy?",
     "En el tramo de 4%: $20.000.000 × 4% − $450.632 de rebaja = $349.368, justo lo que te retuvieron."],
    ["¿Cuándo es la Operación Renta?",
     "Generalmente en abril. El SII presenta una propuesta de declaración basada en la información disponible. #{DISCLAIMER}"]
  ], input: input)

  # Carla - Two employers and outstanding tax

  carla = seed_user("carla@demo.cl")

  input = seed_year(carla, employers: [
    { income: 14_000_000, withheld: 80_000 },
    { income: 10_000_000, withheld: 40_000 }
  ])

  seed_chat(carla, "¿Por qué tengo que pagar?", [
    ["¿Por qué tengo que pagar si ya me retuvieron?",
     "Cada empleador pudo calcular tus retenciones considerando solamente el sueldo que te pagaba. Al sumar ambos ingresos, el impuesto anual puede superar las retenciones."],
    ["¿Cómo se calcula?",
     "$24.000.000 × 4% − $450.632 = $509.368 de impuesto anual. Menos los $120.000 retenidos, te quedan $389.368 por pagar."],
    ["¿Cómo evito la sorpresa el próximo año?",
     "Puedes ir guardando esa diferencia cada mes, o volver a estimar si cambia tu sueldo. #{DISCLAIMER}"]
  ], input: input)

  # Diego - Tax refund

  diego = seed_user("diego@demo.cl")

  input = seed_year(diego, employers: [
    { income: 40_000_000, withheld: 2_000_000 }
  ])

  seed_chat(diego, "¿Por qué me devuelven?", [
    ["¿Por qué me devuelven?",
     "Te retuvieron $2.000.000, pero tu impuesto anual es $1.747.963. Pagaste $252.037 de más."],
    ["¿Por qué me retuvieron de más?",
     "Puede ocurrir cuando recibes bonos o tus ingresos varían durante el año, generando diferencias entre las retenciones y el impuesto anual."],
    ["¿Cuándo me llega la devolución?",
     "La fecha de devolución depende del calendario oficial del SII y de las condiciones de tu declaración. #{DISCLAIMER}"]
  ], input: input)

  # Elena - Manual report with four employers

  elena = seed_user("elena@demo.cl")

  seed_year(elena, employers: [
    { income: 12_000_000, withheld: 100_000 },
    { income: 10_000_000, withheld: 80_000 },
    { income: 8_000_000, withheld: 50_000 },
    { income: 6_000_000, withheld: 20_000 }
  ])

  # Conversation without a tax report

  seed_chat(ana, "Nueva consulta tributaria", [
    ["Hola, quiero entender mis impuestos.",
     "¡Hola! Puedo ayudarte. ¿Cuáles fueron tus ingresos anuales imponibles?"]
  ])

  # Conversation with an unfinished tax report

  seed_chat(bruno, "Reporte pendiente de completar", [
    ["Tengo un solo empleador y mi renta imponible anual fue de $18.000.000.",
     "He identificado tu renta anual. ¿Cuánto te retuvieron durante el año? Puedes completar ese dato en la tarjeta del reporte."]
  ], draft: {
    "annual_taxable_income_clp" => 18_000_000
  })
end

puts "Seeds completed successfully."
puts "Database totals:"
puts "Users: #{User.count}"
puts "Inputs: #{Input.count}"
puts "Outputs: #{Output.count}"
puts "Chats: #{Chat.count}"
puts "Messages: #{Message.count}"
