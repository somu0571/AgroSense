import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

IconData sky(Json data) => switch (data['icon']) {
  '01d' => Icons.wb_sunny_outlined,
  '01n' => Icons.nightlight_round,
  '02d' || '02n' => Icons.wb_cloudy_outlined,
  '03d' || '03n' || '04d' || '04n' => Icons.cloud_outlined,
  '09d' || '09n' || '10d' || '10n' => Icons.water_drop_outlined,
  '11d' || '11n' => Icons.thunderstorm_outlined,
  '13d' || '13n' => Icons.ac_unit,
  '50d' || '50n' => Icons.foggy,
  _ => Icons.cloud_off_outlined,
};
String unit(num? value, String suffix) =>
    value == null ? '—' : '${value.round()}$suffix';
String _clock(BuildContext c, String? local) => local == null
    ? '—'
    : DateFormat.jm(c.l.localeName).format(DateTime.parse(local));
String _updated(BuildContext c, Json w) =>
    c.l.update(c.date(w['updatedAt'], time: true));

class WeatherCard extends StatelessWidget {
  const WeatherCard(this.farms, {super.key});
  final VoidCallback farms;
  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    final w = state.forecast;
    final location = state.farm?['location'] as String? ?? '';
    final missing = location.isEmpty;
    return AnimatedSwitcher(
      duration: motion(c, 280),
      child: w == null && state.fetchingWeather
          ? const WeatherLoading()
          : GestureDetector(
              key: ValueKey(w?['updatedAt']),
              onTap: w == null ? null : () => open(c, const WeatherPage()),
              child: FarmArt(
                height: 172,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            missing ? c.l.localWeather : location,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (w != null) const Icon(Icons.arrow_outward),
                      ],
                    ),
                    small,
                    if (w == null) ...[
                      Text(
                        missing
                            ? c.l.addTown
                            : c.message(
                                state.weatherError ?? c.l.forecastError,
                              ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      small,
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonal(
                            onPressed: farms,
                            child: Text(c.l.setLocation),
                          ),
                          if (!missing)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              onPressed: state.weather,
                              child: Text(c.l.retry),
                            ),
                        ],
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              unit(w['temperature'], '°C'),
                              style: const TextStyle(
                                fontSize: 44,
                                height: 1.12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          wide,
                          Icon(sky(w), size: 34),
                        ],
                      ),
                      Text(
                        w['description'],
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (w['humidity'] != null || w['wind'] != null) ...[
                        small,
                        Wrap(
                          spacing: 14,
                          runSpacing: 6,
                          children: [
                            for (final (icon, label, value) in [
                              (
                                Icons.water_drop_outlined,
                                c.l.humidity,
                                unit(w['humidity'], '%'),
                              ),
                              (
                                Icons.air_rounded,
                                c.l.wind,
                                unit(w['wind'], ' ${c.l.windUnit}'),
                              ),
                            ])
                              Semantics(
                                label: label,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(icon, color: lime, size: 17),
                                    const SizedBox(width: 5),
                                    Text(value),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                      small,
                      Text(
                        '${_updated(c, w)} · OpenWeather',
                        style: const TextStyle(fontSize: 12),
                      ),
                      if (state.offline || state.weatherError != null)
                        Text(c.l.savedForecast),
                      if (w['alerts'].isNotEmpty)
                        Text(
                          (w['alerts'] as List)
                              .cast<String>()
                              .map(c.message)
                              .join(' · '),
                          style: const TextStyle(
                            color: lime,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                    ],
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
    );
  }
}

class WeatherPage extends StatelessWidget {
  const WeatherPage({super.key});
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final w = s.forecast;
    final type = Theme.of(c).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(c.l.farmWeather),
        actions: [
          IconButton(
            tooltip: c.l.refresh,
            onPressed: s.fetchingWeather ? null : s.weather,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Frame(
        AnimatedSwitcher(
          duration: motion(c, 260),
          child: s.fetchingWeather
              ? const Center(child: WeatherLoading())
              : w == null
              ? Center(child: Text(c.message(s.weatherError ?? c.l.noForecast)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    Text(w['place'], style: type.headlineMedium),
                    Text(
                      '${_updated(c, w)} · OpenWeather',
                      style: TextStyle(color: muted(c)),
                    ),
                    if (s.offline || s.weatherError != null)
                      Text(c.l.savedForecast),
                    if (s.weatherError != null)
                      Text(c.message(s.weatherError!)),
                    gap,
                    Row(
                      children: [
                        Icon(sky(w), size: 52, color: primary(c)),
                        wide,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                unit(w['temperature'], '°C'),
                                style: type.headlineLarge,
                              ),
                              Text(w['description'], style: type.titleMedium),
                            ],
                          ),
                        ),
                      ],
                    ),
                    gap,
                    Sheet(
                      Column(
                        children: [
                          for (final (icon, name, value) in [
                            (
                              Icons.thermostat,
                              c.l.feelsLike,
                              unit(w['feelsLike'], '°C'),
                            ),
                            (
                              Icons.water_drop_outlined,
                              c.l.humidity,
                              unit(w['humidity'], '%'),
                            ),
                            (
                              Icons.air,
                              c.l.wind,
                              unit(w['wind'], ' ${c.l.windUnit}'),
                            ),
                            (
                              Icons.wb_twilight,
                              c.l.sunrise,
                              _clock(c, w['sunrise']),
                            ),
                            (
                              Icons.nights_stay_outlined,
                              c.l.sunset,
                              _clock(c, w['sunset']),
                            ),
                          ])
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Icon(icon, size: 21, color: primary(c)),
                                  wide,
                                  Expanded(child: Text(name)),
                                  Flexible(
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: Text(
                                        value,
                                        style: type.titleMedium,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          small,
                          Text(
                            c.l.localTime,
                            style: TextStyle(color: muted(c)),
                          ),
                        ],
                      ),
                    ),
                    if (w['alerts'].isNotEmpty) ...[
                      Section(c.l.alerts),
                      Text(
                        (w['alerts'] as List)
                            .cast<String>()
                            .map(c.message)
                            .join(' · '),
                        style: type.titleMedium,
                      ),
                      Text(c.l.advisory),
                    ],
                    Section(c.l.outlook),
                    for (final day in FarmState.rows(w['days'])) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Icon(sky(day), color: primary(c)),
                            wide,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    DateFormat(
                                      'EEE d MMM',
                                      c.l.localeName,
                                    ).format(DateTime.parse(day['date'])),
                                    style: type.titleMedium,
                                  ),
                                  Text(
                                    day['description'],
                                    style: TextStyle(color: muted(c)),
                                  ),
                                ],
                              ),
                            ),
                            wide,
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${unit(day['low'], '°')} / ${unit(day['high'], '°')}',
                                    style: type.titleMedium,
                                  ),
                                  Text(
                                    '${c.l.rain} ${unit(day['rain'], '%')}',
                                    textAlign: TextAlign.end,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(),
                    ],
                    Text(
                      c.l.rainNote,
                      style: TextStyle(color: muted(c), fontSize: 13),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
