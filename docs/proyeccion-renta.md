# Proyección de renta en el chat

La proyección es para personas naturales residentes en Chile sujetas a la escala general. Un chat corresponde a un año de ingresos. El reporte anual tradicional de certificados AT 2026 sigue siendo independiente.

## Probar en local

Con el entorno de desarrollo habitual y PostgreSQL activos, inicia Rails con `bin/rails server`. Entra a `/chat` con tu usuario y selecciona **Liquidaciones y rentas** en el encabezado. No hay migraciones ni gemas nuevas. La proyección funciona sin llamadas a RubyLLM.

1. Para el año 2026, agrega marzo del empleador 1 con base tributable de $1.500.000 y retención de $22.260. Deja enero a diciembre como período de empleo. El total nominal será $18.000.000.
2. Agrega agosto con base de $2.300.000, retención de $59.331 y bono ya incluido de $500.000. La base regular cambia a $1.800.000 desde agosto. Se esperan $20.000.000 de sueldo anual, $81.591 de retención observada y $263.461 estimados en los meses restantes.
3. Prueba un segundo empleador. Ajusta su período para distinguir meses simultáneos y sucesivos. Un mismo empleador admite una sola base por mes. Para reemplazar un cambio proyectado por una liquidación, quita primero el cambio.
4. Registra bonos adicionales por su efecto sobre la base tributable. Si omites su retención, se calcula la diferencia de IUSC del mes para ese empleador. Para bonos devengados en varios meses usa los importes reliquidados por nómina.
5. Prueba intereses bancarios y confirma la exención solo si corresponde. Para dividendos y ventas, ingresa la base anual actualizada afecta a IGC y únicamente los créditos reembolsables que correspondan. La categoría fuera del IGC permite excluir un monto sin decidir su régimen. Otros impuestos, pérdidas y restituciones se revisan aparte.
6. Guarda y vuelve a abrir la consulta. Edita o quita registros y vuelve a guardar. Una segunda pestaña con una versión anterior debe recibir un conflicto en lugar de sobrescribir el último cambio.

## Alcance y privacidad

- El navegador lee un PDF individual de hasta 5 MB y cuatro páginas mediante PDF.js 5.6.205. Se incluyen los módulos de `pdfjs-dist/build` y la licencia Apache 2.0 en `public/pdfjs-5.6.205`. Para actualizar, sustituye ambos módulos y cambia la ruta en `payslip.js`.
- La lectura reconoce texto seleccionable y etiquetas habituales. Los escaneos, los documentos cifrados y los campos dudosos requieren ingreso manual. Confirma empleador, período y montos antes de agregar cada registro.
- Guardar envía solo el escenario estructurado a `POST /chat/projection`. Se valida la propiedad del chat, el formato y la versión. El campo JSONB `report_draft` conserva la proyección sin incluirla en el historial del modelo. Las cifras se recalculan en el navegador al abrir el chat. Los datos no guardados se pierden al salir de la página.
- El resultado es una simulación voluntaria o una aproximación a la reliquidación. Una diferencia no implica necesariamente una deuda exigible. Revisa los valores oficiales y el Certificado N°6.

## Referencias del SII

- [Escala general y actualización del AT 2026](https://www.sii.cl/valores_y_fechas/renta/2026/personas_naturales.html).
- [UTM 2025](https://www.sii.cl/valores_y_fechas/utm/utm2025.htm) y [UTM 2026](https://www.sii.cl/valores_y_fechas/utm/utm2026.htm). Para 2026 se usa la escala ordinaria en UTA y, provisionalmente, la columna de diciembre de [corrección monetaria](https://www.sii.cl/valores_y_fechas/correccion_monetaria/correccion2026.htm). Verificar los factores con la tabla anual definitiva del AT 2027 antes de usar el resultado para declarar.
- [IUSC mensual](https://www.sii.cl/valores_y_fechas/impuesto_2da_categoria/impuesto2026.htm), [base del impuesto](https://www.sii.cl/preguntas_frecuentes/declaracion_renta/001_140_3545.htm) y [reliquidación anual](https://www.sii.cl/preguntas_frecuentes/declaracion_renta/001_140_2712.htm).
- [Intereses de depósitos y cuentas de ahorro](https://www.sii.cl/preguntas_frecuentes/declaracion_renta/001_140_1289.htm) y [tratamiento del mayor valor bajo el artículo 107](https://www.sii.cl/normativa_legislacion/circulares/2026/circu49.pdf).

## Pruebas

- `node --test test/javascript/projection_test.mjs` con Node 22.15 o superior.
- `bin/rails test test/integration/projections_test.rb test/integration/chat_report_flow_test.rb` con la base de pruebas del proyecto.
