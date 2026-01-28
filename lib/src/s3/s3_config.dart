/// AWS S3 Configuration
class S3Config {
  /// S3 bucket name
  final String bucket;

  /// AWS region
  final String region;

  /// AWS Access Key ID
  final String accessKeyId;

  /// AWS Secret Access Key
  final String secretAccessKey;

  /// AWS Session Token (optional, for temporary credentials)
  final String? sessionToken;

  /// S3 object key prefix (optional)
  final String? prefix;

  /// Custom endpoint (optional, for S3-compatible services)
  final String? endpoint;

  /// Whether to use path style (for some S3-compatible services)
  final bool usePathStyle;

  S3Config({
    required this.bucket,
    required this.region,
    required this.accessKeyId,
    required this.secretAccessKey,
    this.sessionToken,
    this.prefix,
    this.endpoint,
    this.usePathStyle = false,
  });

  /// Create configuration from JSON
  factory S3Config.fromJson(Map<String, dynamic> json) {
    return S3Config(
      bucket: json['bucket'] as String,
      region: json['region'] as String,
      accessKeyId: json['accessKeyId'] as String,
      secretAccessKey: json['secretAccessKey'] as String,
      sessionToken: json['sessionToken'] as String?,
      prefix: json['prefix'] as String?,
      endpoint: json['endpoint'] as String?,
      usePathStyle: json['usePathStyle'] as bool? ?? false,
    );
  }

  /// Convert to JSON
  Map<String, dynamic> toJson() => {
        'bucket': bucket,
        'region': region,
        'accessKeyId': accessKeyId,
        'secretAccessKey': secretAccessKey,
        if (sessionToken != null) 'sessionToken': sessionToken,
        if (prefix != null) 'prefix': prefix,
        if (endpoint != null) 'endpoint': endpoint,
        'usePathStyle': usePathStyle,
      };

  /// Get complete S3 URL
  String getObjectUrl(String key) {
    final fullKey = prefix != null ? '$prefix/$key' : key;
    if (endpoint != null) {
      if (usePathStyle) {
        return '$endpoint/$bucket/$fullKey';
      }
      return '$endpoint/$fullKey';
    }
    return 'https://$bucket.s3.$region.amazonaws.com/$fullKey';
  }

  /// Copy configuration with overridden fields
  S3Config copyWith({
    String? bucket,
    String? region,
    String? accessKeyId,
    String? secretAccessKey,
    String? sessionToken,
    String? prefix,
    String? endpoint,
    bool? usePathStyle,
  }) {
    return S3Config(
      bucket: bucket ?? this.bucket,
      region: region ?? this.region,
      accessKeyId: accessKeyId ?? this.accessKeyId,
      secretAccessKey: secretAccessKey ?? this.secretAccessKey,
      sessionToken: sessionToken ?? this.sessionToken,
      prefix: prefix ?? this.prefix,
      endpoint: endpoint ?? this.endpoint,
      usePathStyle: usePathStyle ?? this.usePathStyle,
    );
  }

  @override
  String toString() =>
      'S3Config(bucket: $bucket, region: $region, prefix: $prefix)';
}
