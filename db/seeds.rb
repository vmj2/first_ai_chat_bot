# Prevent demo seeds from running in production
if Rails.env.production?
  puts "Demo seeds are disabled in production."
  return
end

DISCLAIMER = "Recuerda que es una estimación con la tabla del SII y no reemplaza tu declaración."

def seed_year(user, income:, withheld:, employers: 1)
  input = user.inputs.find_or_create_by!(
    tax_year: TaxCalculator::TAX_YEAR,
    employer_count: employers,
    has_other_income: false,
    annual_taxable_income_clp: income,
    annual_tax_withheld_clp: withheld
  )

  calculator = TaxCalculator.new(income, withheld)

  input.outputs.find_or_create_by!(
    tax_year: input.tax_year,
    rules_version: TaxCalculator::RULES_VERSION,
    calculated_tax_clp: calculator.calculated_tax_clp,
    withheld_tax_clp: withheld,
    inputs_snapshot: { income: income, withheld: withheld },
    breakdown: {
      factor: calculator.bracket[:factor],
      deduction: calculator.bracket[:deduction]
    }
  )

  input
end

def seed_chat(input, title, conversation)
  chat = input.chats.find_or_create_by!(title: title)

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
end

ActiveRecord::Base.transaction do
  puts "Creating demo users..."

  ana = User.find_or_create_by!(email: "ana@demo.cl") do |user|
    user.password = "123456"
  end

  input = seed_year(ana, income: 10_000_000, withheld: 0)

  seed_chat(input, "¿Tengo que declarar?", [
    ["¿Tengo que declarar?",
     "Tu renta anual de $10.000.000 está bajo 13,5 UTA ($11.265.804), así que estás en el tramo exento. La obligación de declarar depende también de tus otras circunstancias tributarias."],
    ["¿Qué es la UTA?",
     "Es la Unidad Tributaria Anual: la UTM de diciembre multiplicada por 12. El SII la usa para definir los tramos del impuesto."],
    ["¿Y si el próximo año gano más?",
     "Pagarías 4% solo sobre la parte que supere el límite exento, mientras permanezcas en ese tramo. #{DISCLAIMER}"]
  ])

  bruno = User.find_or_create_by!(email: "bruno@demo.cl") do |user|
    user.password = "123456"
  end

  input = seed_year(bruno, income: 20_000_000, withheld: 349_368)

  seed_chat(input, "¿Por qué me sale cero?", [
    ["¿Por qué me sale cero?",
     "En este ejemplo, el impuesto que te retuvieron durante el año coincide con el impuesto anual calculado."],
    ["¿En qué tramo estoy?",
     "En el tramo de 4%: $20.000.000 × 4% − $450.632 de rebaja = $349.368, justo lo que te retuvieron."],
    ["¿Cuándo es la Operación Renta?",
     "Generalmente en abril. El SII presenta una propuesta de declaración basada en la información disponible. #{DISCLAIMER}"]
  ])

  carla = User.find_or_create_by!(email: "carla@demo.cl") do |user|
    user.password = "123456"
  end

  input = seed_year(carla, income: 24_000_000, withheld: 120_000, employers: 2)

  seed_chat(input, "¿Por qué tengo que pagar?", [
    ["¿Por qué tengo que pagar si ya me retuvieron?",
     "Cada empleador pudo calcular tus retenciones considerando solamente el sueldo que te pagaba. Al sumar ambos ingresos, el impuesto anual puede superar las retenciones."],
    ["¿Cómo se calcula?",
     "$24.000.000 × 4% − $450.632 = $509.368 de impuesto anual. Menos los $120.000 retenidos, te quedan $389.368 por pagar."],
    ["¿Cómo evito la sorpresa el próximo año?",
     "Puedes ir guardando esa diferencia cada mes, o volver a estimar si cambia tu sueldo. #{DISCLAIMER}"]
  ])

  diego = User.find_or_create_by!(email: "diego@demo.cl") do |user|
    user.password = "123456"
  end

  input = seed_year(diego, income: 40_000_000, withheld: 2_000_000)

  seed_chat(input, "¿Por qué me devuelven?", [
    ["¿Por qué me devuelven?",
     "Te retuvieron $2.000.000, pero tu impuesto anual es $1.747.963. Pagaste $252.037 de más."],
    ["¿Por qué me retuvieron de más?",
     "Puede ocurrir cuando recibes bonos o tus ingresos varían durante el año, generando diferencias entre las retenciones y el impuesto anual."],
    ["¿Cuándo me llega la devolución?",
     "La fecha de devolución depende del calendario oficial del SII y de las condiciones de tu declaración. #{DISCLAIMER}"]
  ])
end

puts "Seeds completed successfully."
puts "Database totals:"
puts "Users: #{User.count}"
puts "Inputs: #{Input.count}"
puts "Outputs: #{Output.count}"
puts "Chats: #{Chat.count}"
puts "Messages: #{Message.count}"
