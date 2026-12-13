import 'dart:ui' show Color;

import 'dj_sets.dart';

/// v1.0.13 · Variedad del DJ: cuánto arriesga con canciones nuevas.
/// Persistente por usuario (ver [DjPrefs]) y conectada a [DjSetEngine].
enum DjVariety {
  familiar(
    'Más de lo que ya escucho',
    'Prioriza tus favoritas, descargas e historial',
  ),
  balanced('Equilibrado', 'Mezcla lo tuyo con algo nuevo'),
  discover('Más descubrimientos', 'Más canciones nuevas dentro de tus estilos');

  final String label;
  final String hint;
  const DjVariety(this.label, this.hint);

  static DjVariety parse(String? name) => DjVariety.values.firstWhere(
    (v) => v.name == name,
    orElse: () => DjVariety.balanced,
  );

  /// Bono de puntaje según por qué entró la canción al set.
  double reasonBonus(DjReason r) => switch (this) {
    DjVariety.familiar => switch (r) {
      DjReason.favorite => 1.6,
      DjReason.forgotten => 0.6,
      DjReason.fresh => -1.2,
      DjReason.sameVibe => -0.6,
    },
    DjVariety.balanced => switch (r) {
      DjReason.fresh => 0.6,
      _ => 0.0,
    },
    DjVariety.discover => switch (r) {
      DjReason.fresh => 2.2,
      DjReason.sameVibe => 0.8,
      DjReason.favorite => -0.6,
      DjReason.forgotten => 0.0,
    },
  };

  /// Cuántas canciones del set (de 5) deberían ser «nuevas para ti» como
  /// mínimo cuando hay suficientes (estilo / mezcla).
  int get freshSlots => switch (this) {
    DjVariety.familiar => 0,
    DjVariety.balanced => 2,
    DjVariety.discover => 3,
  };

  /// Cuántas semillas del usuario entran primero en un set de estilo.
  int get favoriteSlots => switch (this) {
    DjVariety.familiar => 4,
    DjVariety.balanced => 2,
    DjVariety.discover => 1,
  };

  /// Peso extra de cada tipo de set en la rotación.
  double kindWeight(DjKind k) => switch (this) {
    DjVariety.familiar => switch (k) {
      DjKind.favorites => 0.9,
      DjKind.forgotten => 0.4,
      DjKind.fresh => -0.8,
      DjKind.noRepeat => -0.2,
      _ => 0.0,
    },
    DjVariety.balanced => 0.0,
    DjVariety.discover => switch (k) {
      DjKind.fresh => 1.1,
      DjKind.noRepeat => 0.5,
      DjKind.favorites => -0.5,
      _ => 0.0,
    },
  };
}

/// Parte del día (hora local del dispositivo).
enum DjDayPart {
  madrugada('Madrugada'),
  manana('Mañana'),
  tarde('Tarde'),
  noche('Noche');

  final String label;
  const DjDayPart(this.label);

  static DjDayPart forHour(int hour) {
    final h = hour % 24;
    if (h < 5) return DjDayPart.madrugada;
    if (h < 12) return DjDayPart.manana;
    if (h < 19) return DjDayPart.tarde;
    return DjDayPart.noche;
  }
}

/// Perfil de energía que el DJ busca (0 = muy tranquilo, 1 = muy prendido).
/// [weight] es cuánto pesa frente al gusto del usuario: SIEMPRE suave, el
/// gusto manda (nunca pone algo fuera de tus estilos por energía).
class DjEnergyProfile {
  final double target;
  final double weight;
  final String label;
  const DjEnergyProfile(this.target, this.weight, this.label);

  /// Castigo de puntaje por alejarse de la energía buscada.
  double penalty(double energy) => (energy - target).abs() * weight;

  /// v1.0.13 · Modo automático por hora: mañana arranca progresivo (cada
  /// set sube un poco), tarde / tráfico ritmo constante, noche y
  /// madrugada más relajado.
  static DjEnergyProfile forHour(int hour, {int setIndex = 0}) {
    switch (DjDayPart.forHour(hour)) {
      case DjDayPart.madrugada:
        return const DjEnergyProfile(0.25, 1.4, 'Madrugada tranquila');
      case DjDayPart.manana:
        final t = (0.38 + setIndex * 0.07).clamp(0.38, 0.68).toDouble();
        return DjEnergyProfile(t, 1.2, 'Arranque progresivo');
      case DjDayPart.tarde:
        return const DjEnergyProfile(0.6, 1.0, 'Ritmo constante');
      case DjDayPart.noche:
        return const DjEnergyProfile(0.38, 1.2, 'Noche relajada');
    }
  }
}

/// v1.0.13 · Modos rápidos de actividad del DJ (app y Android Auto).
enum DjActivity {
  manejo(
    'Manejo',
    'Ritmo constante para el camino',
    DjEnergyProfile(0.62, 4.0, 'Manejo'),
    DjKind.favorites,
    DjPalette('Manejo', [
      Color(0xFF0EA5E9),
      Color(0xFF2563EB),
      Color(0xFF22D3EE),
    ]),
  ),
  enfoque(
    'Enfoque',
    'Tranquilo y sin sobresaltos',
    DjEnergyProfile(0.35, 5.0, 'Enfoque'),
    DjKind.relax,
    DjPalette('Enfoque', [
      Color(0xFF0F766E),
      Color(0xFF14B8A6),
      Color(0xFF5EEAD4),
    ]),
  ),
  entreno(
    'Entreno',
    'Energía alta para moverte',
    DjEnergyProfile(0.88, 6.0, 'Entreno'),
    DjKind.energy,
    DjPalette('Entreno', [
      Color(0xFFDC2626),
      Color(0xFFF97316),
      Color(0xFFFACC15),
    ]),
  ),
  chill(
    'Chill',
    'Suave para relajarte',
    DjEnergyProfile(0.22, 5.0, 'Chill'),
    DjKind.relax,
    DjPalette('Chill', [
      Color(0xFF7C3AED),
      Color(0xFFDB2777),
      Color(0xFFF0ABFC),
    ]),
  );

  final String label;
  final String subtitle;
  final DjEnergyProfile energy;
  final DjKind firstKind;
  final DjPalette palette;
  const DjActivity(
    this.label,
    this.subtitle,
    this.energy,
    this.firstKind,
    this.palette,
  );

  static DjActivity? parse(String? name) {
    for (final a in DjActivity.values) {
      if (a.name == name) return a;
    }
    return null;
  }

  DjRequest get firstRequest => DjRequest(firstKind);

  /// Peso extra de cada tipo de set mientras el modo está activo.
  double kindWeight(DjKind k) => switch (this) {
    DjActivity.manejo => switch (k) {
      DjKind.favorites || DjKind.style => 0.6,
      DjKind.relax => -0.4,
      _ => 0.0,
    },
    DjActivity.enfoque => switch (k) {
      DjKind.relax || DjKind.forgotten => 0.8,
      DjKind.energy => -0.9,
      _ => 0.0,
    },
    DjActivity.entreno => switch (k) {
      DjKind.energy => 1.4,
      DjKind.relax => -1.2,
      _ => 0.0,
    },
    DjActivity.chill => switch (k) {
      DjKind.relax => 1.4,
      DjKind.energy => -1.2,
      _ => 0.0,
    },
  };
}

/// Ajustes que el motor de sets recibe (variedad + energía buscada).
class DjTuning {
  final DjVariety variety;
  final DjEnergyProfile? energy;
  final DjActivity? activity;
  const DjTuning({
    this.variety = DjVariety.balanced,
    this.energy,
    this.activity,
  });

  static const DjTuning none = DjTuning();

  /// Energía efectiva: la del modo de actividad o, si no, la de la hora.
  DjEnergyProfile? get effectiveEnergy => activity?.energy ?? energy;

  double kindWeight(DjKind k) =>
      variety.kindWeight(k) + (activity?.kindWeight(k) ?? 0);
}
