class PlantResult {
  const PlantResult({
    required this.commonName,
    required this.scientificName,
    required this.confidence,
  });

  final String commonName;
  final String scientificName;
  final double confidence;
}
