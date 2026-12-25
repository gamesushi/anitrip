import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/profile/city_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

PilgrimageWork _work(String id, String city) => PilgrimageWork(
  id: id,
  title: id,
  subtitle: '',
  city: city,
  source: WorkSource.manual,
);

PilgrimagePoint _point(String id, PilgrimageWork work) => PilgrimagePoint(
  id: id,
  work: work,
  name: id,
  subtitle: '',
  position: const LatLng(35, 135),
  episodeLabel: '',
  referenceLabel: '',
);

PilgrimageVisitRecord _record(String pointId, PilgrimageWork work) =>
    PilgrimageVisitRecord(
      id: 'r-$pointId-${DateTime.now().microsecondsSinceEpoch}',
      planId: 'p',
      pointId: pointId,
      workId: work.id,
      photoPath: 'x.jpg',
      referenceMode: 'none',
      capturedAt: DateTime(2026),
    );

void main() {
  final uji = _work('uji', '宇治市 / 2015');
  final kyoto = _work('kyoto', '京都市');
  final tokyo = _work('tokyo', '东京都');
  final points = [
    _point('u1', uji),
    _point('u2', uji),
    _point('k1', kyoto),
    _point('k2', kyoto),
    _point('k3', kyoto),
    _point('k4', kyoto),
    _point('t1', tokyo),
  ];
  final works = {
    for (final w in [uji, kyoto, tokyo]) w.id: w,
  };

  test('counts distinct visited points per city and orders lit first', () {
    final progress = cityProgressFor(
      points: points,
      records: [
        _record('u1', uji),
        _record('u1', uji), // a second check-in at the same point
        _record('k1', kyoto),
      ],
      worksById: works,
    );
    expect(progress.map((c) => c.city), ['宇治市', '京都市', '东京都']);
    expect(progress[0].visited, 1);
    expect(progress[0].total, 2);
    expect(progress[0].checkins, 2);
    expect(progress[1].fraction, 0.25);
    expect(progress[2].lit, isFalse);
  });

  test('a check-in at a point no longer in the plan still counts', () {
    final progress = cityProgressFor(
      points: const [],
      records: [_record('gone', uji)],
      worksById: works,
    );
    expect(progress.single.visited, 1);
    expect(progress.single.total, 1);
  });

  test('works without a city are left out', () {
    final none = _work('none', ' ');
    expect(
      cityProgressFor(
        points: [_point('n', none)],
        records: const [],
        worksById: {'none': none},
      ),
      isEmpty,
    );
  });
}
