import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import 'challenges_tab.dart';
import 'library_tab.dart';
import 'plans_tab.dart';
import 'schedule_tab.dart';

/// Sección «Planificación»: planes de entrenamiento (plantillas), biblioteca de ejercicios,
/// retos medibles y horario semanal del equipo.
class PlanningHubScreen extends StatefulWidget {
  const PlanningHubScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<PlanningHubScreen> createState() => _PlanningHubScreenState();
}

class _PlanningHubScreenState extends State<PlanningHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _controller = TabController(
    length: 4,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 3),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'PLANIFICAR ANTES DE LLEGAR A LA CANCHA',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: AppColors.inkSoft,
                fontFamily: kBodyFont,
              ),
            ),
            const Text(
              'Planificación',
              style: TextStyle(
                fontFamily: kDisplayFont,
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _controller,
          labelColor: AppColors.canvas,
          unselectedLabelColor: AppColors.ink,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          labelStyle: const TextStyle(
            fontFamily: kBodyFont,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
          ),
          unselectedLabelStyle: const TextStyle(
            fontFamily: kBodyFont,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
          indicator: BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.circular(12),
          ),
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: Colors.transparent,
          splashBorderRadius: BorderRadius.circular(12),
          tabs: const [
            Tab(text: 'Planes'),
            Tab(text: 'Biblioteca'),
            Tab(text: 'Retos'),
            Tab(text: 'Horario'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _controller,
        children: const [
          PlansTab(),
          LibraryTab(),
          ChallengesTab(),
          ScheduleTab(),
        ],
      ),
    );
  }
}
