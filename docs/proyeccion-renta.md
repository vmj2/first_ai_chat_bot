# Proyección de renta en el chat

El asistente estima el impuesto anual de personas naturales residentes en Chile sujetas a la escala general. Usa una consulta por año de ingresos. Los ingresos de 2025 corresponden al año tributario 2026 y los de 2026 al **año tributario 2027**, con un cálculo provisional.

## Iniciar la consulta

Con PostgreSQL activo y el entorno de desarrollo del proyecto configurado, ejecuta `bin/rails server`. Inicia sesión y abre [el chat local](http://127.0.0.1:3000/chat).

1. Pulsa el **clip** junto al mensaje y selecciona el PDF de una liquidación de sueldo. También puedes elegir **Ingresar a mano**.
2. El asistente pregunta por un dato a la vez. Revisa el mes, el empleador, la base tributable después de cotizaciones y el impuesto único retenido. Escribe un monto por respuesta, en pesos enteros. Indica `0` si la retención fue cero. Si hay un bono puntual dentro de la base, confirma cuánto corresponde al bono para evitar repetirlo en otros meses.
3. Elige **Sí, todo el año**, **Solo ese mes** u **Otro período**. En la última opción, indica primero el mes de inicio y luego el de término. Usa **Corregir datos** si la lectura es incorrecta.
4. Para incorporar otro mes, adjunta su liquidación con el clip después de confirmar el registro anterior. Elige el mismo empleador o agrega otro. Si ya existe una base para ese mes y empleador, el chat pide autorización para reemplazarla.
5. Responde por separado si hay otros empleadores, bonos adicionales e inversiones. Puedes elegir **Calcular con lo ingresado** para omitir las preguntas opcionales. Si corresponde, el chat pide confirmar por separado los requisitos de la exención de intereses.
6. Al finalizar, el chat guarda el reporte y muestra el resultado. Abre **Ver supuestos del cálculo** para revisar cómo se completaron los meses y qué ingresos se consideraron.

Puedes volver a abrir la conversación y continuar desde la pregunta pendiente. **Cancelar borrador** descarta la consulta en curso y conserva los reportes anteriores.

## Consultar, comparar e imprimir versiones

En **Reportes de impuesto** (`/reportes`) se agrupan todas las versiones por año tributario. Cada una tiene número, fecha, hora y resultado.

- **Ver reporte** abre el detalle. Revisa los datos por empleador, el desglose mensual y las inversiones que correspondan. Al final figuran los supuestos guardados con esa versión. Para exportar, pulsa **Imprimir o guardar PDF** y selecciona **Guardar como PDF** en el diálogo del navegador.
- **Usar como base** abre el chat con una copia. También puedes elegir **Usar reporte** en el chat o escribir `Usa el reporte #12 y agrega un bono de $300.000 en noviembre`, sustituyendo el número por el de tu reporte. Al calcular después de un cambio se crea una versión con otro número y se conserva el original.
- **Eliminar** pide confirmación y borra solo la versión elegida. Las versiones creadas a partir de ella conservan sus datos. La eliminación es irreversible.

Si prefieres completar un formulario, en **Reportes de impuesto** abre **Proyectar renta**. Agrega los registros, revisa la vista previa y pulsa **Crear reporte**. Rails vuelve a calcular los importes al guardar. **Cálculo manual** admite los totales anuales actualizados de los certificados de sueldo de 2025.

## Pruebas locales con datos ficticios

### Dos liquidaciones y un bono incluido

Para el mismo empleador, usa estos datos de 2026. Puedes adjuntar un PDF por mes o ingresar las cifras a mano.

| Mes | Base tributable | Impuesto retenido | Bono incluido en la base |
| --- | ---: | ---: | ---: |
| Marzo | $1.500.000 | $22.260 | $0 |
| Agosto | $2.300.000 | $59.331 | $500.000 |

1. Confirma marzo para todo el año. Responde **No** a las preguntas sobre otros empleadores, bonos e inversiones. El primer reporte debe mostrar $18.000.000 de sueldo nominal.
2. Continúa con el mismo reporte y agrega agosto al empleador 1. Confirma la nueva liquidación y termina el cálculo. Verifica que el primer reporte siga disponible. La base regular es $1.500.000 de enero a julio y $1.800.000 desde agosto. Solo agosto incluye los $500.000 del bono.
3. Comprueba el desglose de la segunda versión.

| Concepto | Resultado esperado |
| --- | ---: |
| Sueldo anual nominal | $20.000.000 |
| Retención informada en los dos meses | $81.591 |
| Retención estimada para los otros diez meses | $263.461 |
| Retención anual nominal | $345.052 |
| Base anual actualizada a diciembre | $20.468.300 |
| Retenciones actualizadas | $352.685 |
| Impuesto anual estimado | $346.975 |
| Posible devolución | $5.710 |

El saldo compara el impuesto anual con las retenciones actualizadas y los créditos aplicables. Una nómina correcta puede dar diferencias al actualizar y combinar los meses. Una estimación de pago o devolución no determina por sí sola la obligación de declarar ni el resultado definitivo del SII.

### Otros casos

| Caso | Acción y comprobación |
| --- | --- |
| Período parcial | En otra consulta, limita la liquidación de marzo a marzo–junio. El sueldo nominal debe sumar $6.000.000. |
| Cambio de sueldo | Parte de marzo, indica empleo de marzo a septiembre y registra $1.800.000 de nueva base mensual desde julio. El cambio rige desde julio y el sueldo nominal suma $11.400.000. |
| Segundo empleador | Agrega una liquidación de otro empleador en un mes ya cubierto. Verifica que las retenciones se calculen por separado y que el reporte identifique la coincidencia. |
| Bono adicional | Desde la segunda versión del ejemplo, agrega $300.000 tributables en noviembre y elige **Estimar retención**. El sueldo anual nominal pasa a $20.300.000 y la retención estimada adicional a $275.461. |
| Inversiones | Con solo sueldos e intereses bancarios, confirma los requisitos de la exención y prueba el límite de 20 UTM de diciembre. Al superarlo se incorpora el interés completo. Con dividendos u otras inversiones afectas, verifica los montos y créditos del certificado. |
| Datos incompletos | Si falta la retención de la liquidación, intenta calcular antes de responder. La pregunta debe seguir pendiente. Si dos pestañas muestran el mismo turno, la respuesta antigua no debe confirmar la pregunta siguiente. |

## Alcance y privacidad

- El navegador usa PDF.js 5.6.205 para leer una liquidación por archivo, de hasta 5 MB y cuatro páginas, con texto seleccionable. Los escaneos, los documentos protegidos y los campos ambiguos requieren ingreso manual. La licencia Apache 2.0 y los módulos de `pdfjs-dist/build` están en `public/pdfjs-5.6.205`. Para actualizar, sustituye ambos módulos y cambia la ruta en `payslip.js`.
- El archivo y el texto completo permanecen en el dispositivo. Al elegir el PDF, el navegador envía a Rails los campos detectados y un indicador de posible bono. La conversación y el borrador se guardan en el servidor. Las preguntas guiadas y el cálculo no requieren RubyLLM. Las consultas libres pueden usar el modelo, así que evita pegar documentos o datos personales en el chat.
- El reporte conserva los datos confirmados, los resultados, los supuestos y, cuando corresponde, el número del reporte de origen. Para la proyección mensual, el cálculo usa la última base regular conocida de cada empleador dentro de su período. La primera liquidación puede servir de referencia para los meses anteriores. Un aumento de sueldo se aplica solo desde su mes.
- **Total anual 2025** usa la suma de los importes ya actualizados de todos los empleadores. El asistente evita sumar otra vez las liquidaciones o los cambios de sueldo de ese año. Para agregar un bono que quedó fuera del total anual, indica su retención efectiva, incluso si fue cero. Para bonos devengados en varios meses usa los importes reliquidados por nómina.
- Para las inversiones, ingresa el interés real positivo o la base anual actualizada afecta al impuesto global complementario (IGC) que indique el certificado, junto con los créditos reembolsables aplicables. El precio de venta completo no representa la ganancia. **Fuera del IGC** excluye un monto del cálculo y deja pendiente cualquier impuesto separado. La simulación no determina el régimen de cada venta, pérdidas, restituciones ni deducciones adicionales.

## Referencias del SII

- [Escala general y actualización del año tributario 2026](https://www.sii.cl/valores_y_fechas/renta/2026/personas_naturales.html).
- [UTM 2025](https://www.sii.cl/valores_y_fechas/utm/utm2025.htm) y [UTM 2026](https://www.sii.cl/valores_y_fechas/utm/utm2026.htm). Para 2026 se usa la escala ordinaria en UTA y, provisionalmente, la columna de diciembre de [corrección monetaria](https://www.sii.cl/valores_y_fechas/correccion_monetaria/correccion2026.htm). Verificar los factores con la tabla anual definitiva del año tributario 2027 antes de usar el resultado para declarar.
- [IUSC mensual](https://www.sii.cl/valores_y_fechas/impuesto_2da_categoria/impuesto2026.htm), [base del impuesto](https://www.sii.cl/preguntas_frecuentes/declaracion_renta/001_140_3545.htm) y [reliquidación anual](https://www.sii.cl/preguntas_frecuentes/declaracion_renta/001_140_2712.htm).
- [Intereses de depósitos y cuentas de ahorro](https://www.sii.cl/preguntas_frecuentes/declaracion_renta/001_140_1289.htm) y [tratamiento del mayor valor bajo el artículo 107](https://www.sii.cl/normativa_legislacion/circulares/2026/circu49.pdf).

## Pruebas automatizadas

- Con la base de pruebas de Rails, ejecuta `bin/rails test test/integration/chat_interview_test.rb test/integration/chat_report_flow_test.rb test/integration/projections_test.rb test/integration/reports_flow_test.rb test/services/projection_report_test.rb`.
- Para el cálculo del navegador y la extracción de campos, ejecuta `node --test test/javascript/projection_test.mjs` con Node 22.15 o superior. Node 20 no incluye la API de módulos que usa esta prueba.
