import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

final _timeZoneData = (() {
  tz_data.initializeTimeZones();
  return tz.timeZoneDatabase;
})();

class City {
  final String name;
  final List<String> aliases;
  final double lat; // 纬度, 北纬正
  final double lon; // 经度, 东经正
  final String timeZone;
  final double? fixedOffsetHours;

  const City(this.name, this.aliases, this.lat, this.lon, this.timeZone)
      : fixedOffsetHours = null;

  const City.fixed(this.name, this.lat, this.lon, double offsetHours)
      : aliases = const [],
        timeZone = '',
        fixedOffsetHours = offsetHours;

  // Resolve the entered calendar fields in the birthplace, regardless of
  // the device's timezone. Reject gaps and repeated times at clock changes.
  Duration offsetAt(DateTime clock) {
    final fixed = fixedOffsetHours;
    if (fixed != null) return Duration(minutes: (fixed * 60).round());
    final location = _timeZoneData.get(timeZone);
    final wall = DateTime.utc(clock.year, clock.month, clock.day, clock.hour,
        clock.minute, clock.second);
    final offsets = {
      for (final days in [-2, 0, 2])
        location
            .timeZone(wall.add(Duration(days: days)).millisecondsSinceEpoch)
            .offset,
    };
    final matched = offsets.where((offset) {
      final instant = wall.subtract(offset);
      return location.timeZone(instant.millisecondsSinceEpoch).offset == offset;
    }).toList();
    if (matched.isEmpty) {
      throw ArgumentError('该出生时间处于 $timeZone 的调钟跳过时段，请核对钟表时间');
    }
    if (matched.length > 1) {
      final choices = matched.map(formatUtcOffset).join(' / ');
      throw ArgumentError('该出生时间在 $timeZone 重复出现，请填写经度纬度和准确时差 '
          '($choices)，格式为 纬度,经度,时差');
    }
    return matched.single;
  }

  String timeZoneLabel(Duration offset) => timeZone.isEmpty
      ? formatUtcOffset(offset)
      : '$timeZone (${formatUtcOffset(offset)})';
}

const List<City> cities = [
  // 中国
  City('北京', ['Beijing', 'beijing'], 39.9042, 116.4074, 'Asia/Shanghai'),
  City('上海', ['Shanghai', 'shanghai'], 31.2304, 121.4737, 'Asia/Shanghai'),
  City('广州', ['Guangzhou'], 23.1291, 113.2644, 'Asia/Shanghai'),
  City('深圳', ['Shenzhen'], 22.5431, 114.0579, 'Asia/Shanghai'),
  City('杭州', ['Hangzhou'], 30.2741, 120.1551, 'Asia/Shanghai'),
  City('南京', ['Nanjing'], 32.0603, 118.7969, 'Asia/Shanghai'),
  City('武汉', ['Wuhan'], 30.5928, 114.3055, 'Asia/Shanghai'),
  City('成都', ['Chengdu'], 30.5728, 104.0668, 'Asia/Shanghai'),
  City('重庆', ['Chongqing'], 29.5630, 106.5516, 'Asia/Shanghai'),
  City('西安', ['Xi\'an', 'Xian'], 34.3416, 108.9398, 'Asia/Shanghai'),
  City('天津', ['Tianjin'], 39.3434, 117.3616, 'Asia/Shanghai'),
  City('苏州', ['Suzhou'], 31.2989, 120.5853, 'Asia/Shanghai'),
  City('青岛', ['Qingdao'], 36.0671, 120.3826, 'Asia/Shanghai'),
  City('郑州', ['Zhengzhou'], 34.7466, 113.6253, 'Asia/Shanghai'),
  City('长沙', ['Changsha'], 28.2282, 112.9388, 'Asia/Shanghai'),
  City('厦门', ['Xiamen'], 24.4798, 118.0894, 'Asia/Shanghai'),
  City('哈尔滨', ['Harbin'], 45.8038, 126.5350, 'Asia/Shanghai'),
  City('沈阳', ['Shenyang'], 41.8057, 123.4315, 'Asia/Shanghai'),
  City('大连', ['Dalian'], 38.9140, 121.6147, 'Asia/Shanghai'),
  City('昆明', ['Kunming'], 25.0389, 102.7183, 'Asia/Shanghai'),
  City('福州', ['Fuzhou'], 26.0745, 119.2965, 'Asia/Shanghai'),
  City('合肥', ['Hefei'], 31.8206, 117.2272, 'Asia/Shanghai'),
  City('济南', ['Jinan'], 36.6512, 117.1201, 'Asia/Shanghai'),
  City('南宁', ['Nanning'], 22.8170, 108.3669, 'Asia/Shanghai'),
  City('南昌', ['Nanchang'], 28.6829, 115.8581, 'Asia/Shanghai'),
  City('贵阳', ['Guiyang'], 26.6470, 106.6302, 'Asia/Shanghai'),
  City('兰州', ['Lanzhou'], 36.0611, 103.8343, 'Asia/Shanghai'),
  City('乌鲁木齐', ['Urumqi'], 43.8256, 87.6168, 'Asia/Shanghai'),
  City('拉萨', ['Lhasa'], 29.6520, 91.1721, 'Asia/Shanghai'),
  City('呼和浩特', ['Hohhot'], 40.8414, 111.7519, 'Asia/Shanghai'),
  City('香港', ['Hong Kong', 'HongKong'], 22.3193, 114.1694, 'Asia/Hong_Kong'),
  City('澳门', ['Macao', 'Macau'], 22.1987, 113.5439, 'Asia/Macau'),
  City('台北', ['Taipei'], 25.0330, 121.5654, 'Asia/Taipei'),
  // 海外常见
  City('东京', ['Tokyo'], 35.6762, 139.6503, 'Asia/Tokyo'),
  City('首尔', ['Seoul'], 37.5665, 126.9780, 'Asia/Seoul'),
  City('新加坡', ['Singapore'], 1.3521, 103.8198, 'Asia/Singapore'),
  City('曼谷', ['Bangkok'], 13.7563, 100.5018, 'Asia/Bangkok'),
  City('伦敦', ['London'], 51.5074, -0.1278, 'Europe/London'),
  City('巴黎', ['Paris'], 48.8566, 2.3522, 'Europe/Paris'),
  City('柏林', ['Berlin'], 52.5200, 13.4050, 'Europe/Berlin'),
  City('纽约', ['New York', 'NewYork'], 40.7128, -74.0060, 'America/New_York'),
  City('洛杉矶', ['Los Angeles'], 34.0522, -118.2437, 'America/Los_Angeles'),
  City('旧金山', ['San Francisco'], 37.7749, -122.4194, 'America/Los_Angeles'),
  City('悉尼', ['Sydney'], -33.8688, 151.2093, 'Australia/Sydney'),
  City('莫斯科', ['Moscow'], 55.7558, 37.6173, 'Europe/Moscow'),
];

/// 模糊查找城市. 返回 null 表示没找到.
City? findCity(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return null;
  for (final c in cities) {
    if (c.name == query) return c;
    if (c.aliases.any((a) => a.toLowerCase() == q)) return c;
    if (q.contains(c.name) || c.name.contains(query)) return c;
  }
  return null;
}

/// 解析 "lat,lon[,IANA 时区或 UTC 小时偏移]"。旧坐标格式使用 UTC+8。
City? parseLatLon(String input) {
  final parts = input.split(',').map((s) => s.trim()).toList();
  if (parts.length < 2 || parts.length > 3) return null;
  final lat = double.tryParse(parts[0]);
  final lon = double.tryParse(parts[1]);
  if (lat == null ||
      lon == null ||
      !lat.isFinite ||
      !lon.isFinite ||
      lat.abs() > 90 ||
      lon.abs() > 180) {
    return null;
  }
  final name = '坐标 ${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}';
  if (parts.length == 2) return City.fixed(name, lat, lon, 8);
  final zone = parts[2];
  final offset = double.tryParse(zone);
  if (offset != null && offset.isFinite && offset >= -12 && offset <= 14) {
    return City.fixed(name, lat, lon, offset);
  }
  return _timeZoneData.locations.containsKey(zone)
      ? City(name, const [], lat, lon, zone)
      : null;
}

String formatUtcOffset(Duration offset) {
  final minutes = offset.inMinutes.abs();
  final hours = (minutes ~/ 60).toString().padLeft(2, '0');
  final remainder = (minutes % 60).toString().padLeft(2, '0');
  return 'UTC${offset.isNegative ? '-' : '+'}$hours:$remainder';
}

// UTC is an unambiguous container for the civil calendar fields here. The
// actual UTC instant is obtained by subtracting the birth place's offset.
DateTime birthClock(int year, int month, int day, int hour, int minute) {
  final clock = DateTime.utc(year, month, day, hour, minute);
  if (clock.year != year ||
      clock.month != month ||
      clock.day != day ||
      clock.hour != hour ||
      clock.minute != minute) {
    throw ArgumentError('出生日期或时间无效，请核对年月日和时分');
  }
  return clock;
}
