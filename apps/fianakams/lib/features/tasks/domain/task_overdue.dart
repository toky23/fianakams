import '../../../core/domain/local_time.dart';
import '../../farms/domain/farm.dart';
import 'task_item.dart';

/// Identifiants des tâches en retard : ouvertes, avec une date civile strictement antérieure à
/// aujourd'hui dans le fuseau de **leur** ferme. [farms] est le périmètre déjà autorisé (`FarmScope`) ;
/// [now] vient de `clockProvider`. Le fuseau de l'appareil et l'heure prévue de la tâche ne sont jamais lus.
///
/// Une tâche dont la ferme est hors périmètre, dont le fuseau est absent ou non pris en charge, ou dont
/// la date est invalide n'est pas classée en retard (affichage normal, sans erreur).
Set<String> overdueTaskIds({required Iterable<TaskItem> tasks, required Iterable<Farm> farms, required DateTime now}) {
  final todayByFarm = <String, String?>{for (final farm in farms) farm.id: _todayIn(farm.timezone, now)};
  return {
    for (final task in tasks)
      if (todayByFarm[task.farmId] case final today? when task.isOverdueOn(today)) task.id,
  };
}

String? _todayIn(String timezone, DateTime now) {
  try {
    return localDateIn(timezone, now);
  } on ArgumentError {
    return null;
  }
}
