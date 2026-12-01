import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';

void showMessage(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? Brand.danger : Brand.ink,
    ));
}

String errorText(Object e) {
  if (e is AppException) return e.message;
  final s = e.toString();
  if (s.contains('permission-denied')) {
    return 'You do not have permission to do that.';
  }
  if (s.contains('unavailable') || s.contains('network')) {
    return 'No internet connection. Please try again.';
  }
  return s.replaceFirst('Exception: ', '');
}

/// Builds from a stream with loading / error handling.
/// The stream must be created once (e.g. in initState), not inside build().
class StreamBody<T> extends StatelessWidget {
  const StreamBody({super.key, required this.stream, required this.builder});

  final Stream<T> stream;
  final Widget Function(BuildContext context, T data) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<T>(
      stream: stream,
      builder: (context, snap) {
        if (snap.hasError) return ErrorView(error: snap.error!);
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return builder(context, snap.data as T);
      },
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 40, color: Brand.danger),
            const SizedBox(height: 12),
            Text(errorText(error),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Brand.muted)),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: tint(Brand.primary, 0.5)),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Brand.ink)),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Brand.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  Color get _color {
    switch (status) {
      case SpotStatus.approved:
      case BookingStatus.completed:
      case DisputeStatus.resolved:
      case PayStatus.paid:
        return Brand.ok;
      case SpotStatus.pending:
      case DisputeStatus.open:
      case PayStatus.cashDue:
        return Brand.amber;
      case SpotStatus.rejected:
      case SpotStatus.suspended:
      case BookingStatus.cancelled:
        return Brand.danger;
      case BookingStatus.confirmed:
      case DisputeStatus.inReview:
        return Brand.primary;
      default:
        return Brand.muted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = status.replaceAll('_', ' ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tint(_color, 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label.isEmpty ? '-' : label[0].toUpperCase() + label.substring(1),
        style: TextStyle(
            fontSize: 12, fontWeight: FontWeight.w600, color: _color),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color = Brand.primary,
    this.hint,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: tint(color, 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Brand.ink)),
          ),
          Text(label,
              style: const TextStyle(fontSize: 12, color: Brand.muted)),
          if (hint != null)
            Text(hint!,
                style: TextStyle(
                    fontSize: 11, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// 2-column grid of stat cards that sizes itself to its content.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      rows.add(IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: children[i]),
            const SizedBox(width: 12),
            Expanded(
                child: i + 1 < children.length
                    ? children[i + 1]
                    : const SizedBox.shrink()),
          ],
        ),
      ));
      rows.add(const SizedBox(height: 12));
    }
    return Column(children: rows);
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Brand.ink)),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class InfoPill extends StatelessWidget {
  const InfoPill(this.icon, this.text, {super.key, this.color = Brand.muted});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 4),
        Text(text,
            style: TextStyle(
                fontSize: 12.5, color: color, fontWeight: FontWeight.w500)),
      ],
    );
  }
}

/// Simple weekly bar chart (no chart package needed).
class BarChart extends StatelessWidget {
  const BarChart({
    super.key,
    required this.values,
    required this.labels,
    this.color = Brand.primary,
  });

  final List<double> values;
  final List<String> labels;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.fold<double>(0, (m, v) => v > m ? v : m);
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(values[i] == 0 ? '' : money(values[i]),
                        style: const TextStyle(
                            fontSize: 9, color: Brand.muted)),
                    const SizedBox(height: 3),
                    Container(
                      height: maxValue == 0
                          ? 4
                          : 4 + 96 * (values[i] / maxValue),
                      decoration: BoxDecoration(
                        color: values[i] == 0 ? Brand.line : color,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(labels[i],
                        style: const TextStyle(
                            fontSize: 11, color: Brand.muted)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SpotCard extends StatelessWidget {
  const SpotCard({super.key, required this.spot, this.distance, this.onTap});

  final ParkingSpot spot;
  final double? distance;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final free = spot.bookable;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Brand.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: tint(Brand.primary, 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.local_parking_rounded,
                        color: Brand.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(spot.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: Brand.ink)),
                        const SizedBox(height: 2),
                        Text(spot.address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12.5, color: Brand.muted)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(money(spot.pricePerHour),
                          style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Brand.primary)),
                      const Text('per hour',
                          style: TextStyle(fontSize: 11, color: Brand.muted)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  InfoPill(
                    Icons.event_seat_outlined,
                    free
                        ? '${spot.availableSlots} of ${spot.totalSlots} free'
                        : (spot.isOpen ? 'Full' : 'Closed'),
                    color: free ? Brand.ok : Brand.danger,
                  ),
                  if (distance != null)
                    InfoPill(Icons.near_me_outlined, distanceLabel(distance!)),
                  for (final a in spot.amenities.take(2))
                    InfoPill(Icons.check_circle_outline, a),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
