/// Escapa uma célula sem permitir que texto de cadastro vire fórmula na planilha.
/// Números tipados e decimais formatados em colunas numéricas mantêm seu sinal.
String celulaCsv(Object? valor,
    {String separador = ';', bool sempreAspas = false, bool numerico = false}) {
  var texto = '${valor ?? ''}';
  final numero = valor is num ||
      (numerico && RegExp(r'^-?\d+(?:[.,]\d+)?$').hasMatch(texto));
  if (!numero && RegExp(r'^[\s\x00-\x1f\x7f]*[=+\-@\t\r]').hasMatch(texto))
    texto = "'$texto";
  if (sempreAspas ||
      texto.contains(separador) ||
      texto.contains('"') ||
      texto.contains('\n') ||
      texto.contains('\r')) {
    return '"${texto.replaceAll('"', '""')}"';
  }
  return texto;
}
