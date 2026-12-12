puts "Cleaning database..."
Message.destroy_all
Output.destroy_all
Chat.destroy_all
Input.destroy_all
User.destroy_all

DISCLAIMER = "Recuerda que es una estimación con la tabla del SII y no reemplaza tu declaración."

def seed_year(user, income:, withheld:, employers: 1)
  input = user.inputs.create!(
    tax_year: TaxCalculator::TAX_YEAR,
    employer_count: employers,
    has_other_income: false,
    annual_taxable_income_clp: income,
    annual_tax_withheld_clp: withheld
  )
  calculator = TaxCalculator.new(income, withheld)
  input.outputs.create!(
    tax_year: input.tax_year,
    rules_version: TaxCalculator::RULES_VERSION,
    calculated_tax_clp: calculator.calculated_tax_clp,
    withheld_tax_clp: withheld,
    inputs_snapshot: { income: income, withheld: withheld },
    breakdown: { factor: calculator.bracket[:factor], deduction: calculator.bracket[:deduction] }
  )
  input
end

def seed_chat(input, title, conversation)
  chat = input.chats.create!(title: title)
  conversation.each do |question, answer|
    chat.messages.create!(role: "user", content: question)
    chat.messages.create!(role: "assistant", content: answer)
  end
end

puts "Creating users..."

ana = User.create!(email: "ana@demo.cl", password: "123456")
input = seed_year(ana, income: 10_000_000, withheld: 0)
seed_chat(input, "¿Tengo que declarar?", [
  ["¿Tengo que declarar?",
   "Tu renta anual de $10.000.000 está bajo 13,5 UTA ($11.265.804), así que estás en el tramo exento. Si tu único ingreso es tu sueldo, no estás obligada a presentar el F22."],
  ["¿Qué es la UTA?",
   "Es la Unidad Tributaria Anual: la UTM de diciembre multiplicada por 12. El SII la usa para definir los tramos del impuesto."],
  ["¿Y si el próximo año gano más?",
   "Pagarías 4% solo sobre la parte que supere el límite exento, no sobre todo tu ingreso. #{DISCLAIMER}"]
])

bruno = User.create!(email: "bruno@demo.cl", password: "123456")
input = seed_year(bruno, income: 20_000_000, withheld: 349_368)
seed_chat(input, "¿Por qué me sale cero?", [
  ["¿Por qué me sale cero?",
   "Tu empleador te retuvo impuesto cada mes con la tabla mensual del SII. Con un solo sueldo estable, eso ya cuadra con el impuesto anual."],
  ["¿En qué tramo estoy?",
   "En el tramo de 4%: $20.000.000 × 4% − $450.632 de rebaja = $349.368, justo lo que te retuvieron."],
  ["¿Cuándo es la Operación Renta?",
   "En abril. El SII abre el F22 con una propuesta ya completada con lo que informaron tus empleadores. #{DISCLAIMER}"]
])

carla = User.create!(email: "carla@demo.cl", password: "123456")
input = seed_year(carla, income: 24_000_000, withheld: 120_000, employers: 2)
seed_chat(input, "¿Por qué tengo que pagar?", [
  ["¿Por qué tengo que pagar si ya me retuvieron?",
   "Cada empleador te retuvo como si fuera tu único sueldo. Al sumar ambos, tu ingreso queda en un tramo más alto."],
  ["¿Cómo se calcula?",
   "$24.000.000 × 4% − $450.632 = $509.368 de impuesto anual. Menos los $120.000 retenidos, te quedan $389.368 por pagar."],
  ["¿Cómo evito la sorpresa el próximo año?",
   "Puedes ir guardando esa diferencia cada mes, o volver a estimar si cambia tu sueldo. #{DISCLAIMER}"]
])

diego = User.create!(email: "diego@demo.cl", password: "123456")
input = seed_year(diego, income: 40_000_000, withheld: 2_000_000)
seed_chat(input, "¿Por qué me devuelven?", [
  ["¿Por qué me devuelven?",
   "Te retuvieron $2.000.000, pero tu impuesto anual es $1.747.963. Pagaste $252.037 de más."],
  ["¿Por qué me retuvieron de más?",
   "Suele pasar con bonos pagados en un solo mes o sueldos que cambiaron en el año: esos meses se retienen como si fueran tu sueldo normal."],
  ["¿Cuándo me llega la devolución?",
   "Si declaras en abril, el SII normalmente la paga en mayo. #{DISCLAIMER}"]
])

puts "Created #{User.count} users, #{Input.count} inputs, #{Output.count} outputs, #{Chat.count} chats, #{Message.count} messages"
