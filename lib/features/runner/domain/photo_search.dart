List<String> photoSearchBibs(String input) => input
    .split(RegExp(r'[,;]+'))
    .map((bib) => bib.trim().toUpperCase())
    .where((bib) => bib.isNotEmpty)
    .toSet()
    .toList();
