class DailyForecast {
  final String dayNameBn; // e.g., 'আজ', 'আগামীকাল', 'বুধবার'
  final String dateBn; // e.g., '১৫ নভে'
  final String conditionBn; // 'রোদেলা', 'হালকা বৃষ্টি', 'বজ্রসহ বৃষ্টি', 'মেঘলা'
  final double tempMax;
  final double tempMin;
  final int rainProbability;
  final String iconCode;
  final String sunrise;
  final String sunset;
  final String iconUrl;

  const DailyForecast({
    required this.dayNameBn,
    this.dateBn = '',
    required this.conditionBn,
    required this.tempMax,
    required this.tempMin,
    required this.rainProbability,
    required this.iconCode,
    this.sunrise = '6:08 AM',
    this.sunset = '5:15 PM',
    this.iconUrl = '',
  });

  Map<String, dynamic> toJson() => {
    'dayNameBn': dayNameBn,
    'dateBn': dateBn,
    'conditionBn': conditionBn,
    'tempMax': tempMax,
    'tempMin': tempMin,
    'rainProbability': rainProbability,
    'iconCode': iconCode,
    'sunrise': sunrise,
    'sunset': sunset,
    'iconUrl': iconUrl,
  };

  factory DailyForecast.fromJson(Map<String, dynamic> json) => DailyForecast(
    dayNameBn: json['dayNameBn']?.toString() ?? '',
    dateBn: json['dateBn']?.toString() ?? '',
    conditionBn: json['conditionBn']?.toString() ?? '',
    tempMax: (json['tempMax'] as num?)?.toDouble() ?? 30.0,
    tempMin: (json['tempMin'] as num?)?.toDouble() ?? 20.0,
    rainProbability: (json['rainProbability'] as num?)?.toInt() ?? 0,
    iconCode: json['iconCode']?.toString() ?? 'sunny',
    sunrise: json['sunrise']?.toString() ?? '6:08 AM',
    sunset: json['sunset']?.toString() ?? '5:15 PM',
    iconUrl: json['iconUrl']?.toString() ?? '',
  );
}

class WeatherInfoModel {
  final String district;
  final double currentTemp;
  final double feelsLike;
  final int humidity; // percentage
  final int rainProbability; // percentage
  final double windSpeedKmH;
  final String conditionBn;
  final String farmingAdvice;
  final List<DailyForecast> fiveDayForecast;
  final DateTime? fetchedAt;
  final double? lat;
  final double? lon;
  final double? accuracyMeters;
  final double uv;
  final String windDir;
  final String sunrise;
  final String sunset;

  // ৩-দিনের জন্য ব্যাকওয়ার্ড কম্প্যাটিবিলিটি প্রোপার্টি
  List<DailyForecast> get threeDayForecast => fiveDayForecast.take(3).toList();

  const WeatherInfoModel({
    required this.district,
    required this.currentTemp,
    required this.feelsLike,
    required this.humidity,
    required this.rainProbability,
    required this.windSpeedKmH,
    required this.conditionBn,
    required this.farmingAdvice,
    required this.fiveDayForecast,
    this.fetchedAt,
    this.lat,
    this.lon,
    this.accuracyMeters,
    this.uv = 0.0,
    this.windDir = '',
    this.sunrise = '6:08 AM',
    this.sunset = '5:15 PM',
  });

  Map<String, dynamic> toJson() => {
    'district': district,
    'currentTemp': currentTemp,
    'feelsLike': feelsLike,
    'humidity': humidity,
    'rainProbability': rainProbability,
    'windSpeedKmH': windSpeedKmH,
    'conditionBn': conditionBn,
    'farmingAdvice': farmingAdvice,
    'fiveDayForecast': fiveDayForecast.map((f) => f.toJson()).toList(),
    'fetchedAt': fetchedAt?.toIso8601String(),
    'lat': lat,
    'lon': lon,
    'accuracyMeters': accuracyMeters,
    'uv': uv,
    'windDir': windDir,
    'sunrise': sunrise,
    'sunset': sunset,
  };

  factory WeatherInfoModel.fromJson(Map<String, dynamic> json) => WeatherInfoModel(
    district: json['district']?.toString() ?? '',
    currentTemp: (json['currentTemp'] as num?)?.toDouble() ?? 28.0,
    feelsLike: (json['feelsLike'] as num?)?.toDouble() ?? 29.0,
    humidity: (json['humidity'] as num?)?.toInt() ?? 70,
    rainProbability: (json['rainProbability'] as num?)?.toInt() ?? 20,
    windSpeedKmH: (json['windSpeedKmH'] as num?)?.toDouble() ?? 10.0,
    conditionBn: json['conditionBn']?.toString() ?? 'পরিষ্কার আকাশ',
    farmingAdvice: json['farmingAdvice']?.toString() ?? '',
    fiveDayForecast: (json['fiveDayForecast'] as List<dynamic>?)
            ?.map((e) => DailyForecast.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [],
    fetchedAt: json['fetchedAt'] != null ? DateTime.tryParse(json['fetchedAt'].toString()) : null,
    lat: (json['lat'] as num?)?.toDouble(),
    lon: (json['lon'] as num?)?.toDouble(),
    accuracyMeters: (json['accuracyMeters'] as num?)?.toDouble(),
    uv: (json['uv'] as num?)?.toDouble() ?? 0.0,
    windDir: json['windDir']?.toString() ?? '',
    sunrise: json['sunrise']?.toString() ?? '6:08 AM',
    sunset: json['sunset']?.toString() ?? '5:15 PM',
  );
}
