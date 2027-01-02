// Dashboard tab screen - Agenda
// Diseño: DESIGN_DASHBOARD.md

import 'package:flutter/material.dart';

import '../../../core/models/models.dart';
import '../../../app/theme.dart';

/// Pestaña de Agenda: lista de sesiones/partidos programados.
class DashboardAgendaScreen extends StatefulWidget {
  const DashboardAgendaScreen({super.key});

  @override
  State<DashboardAgendaScreen> createState() => _DashboardAgendaScreenState();
}

class _DashboardAgendaScreenState extends State<DashboardAgendaScreen> {
  int _viewMode = 0; // 0: Semana, 1: Mes, 2: Proyectos

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: CustomScrollView(
        slivers: [
          // App Bar
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Agenda',
                    style: Theme.of(context).textTheme.displaySm?.copyWith(
                      fontFamily: kHeadlineFont,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // View Mode Selector
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: SegmentControl(),
            ),
          ),

          // Lista de Actividades
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Text(
                'Esta semana',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontFamily: kBodyFont,
                  color: AppColors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                children: [
                  _ActivityListHeader(day: 'Hoy', date: 'Ene 1'),
                  _ActivityCard(
                    title: 'Práctica',
                    time: '17:00-18:30',
                    status: 'En curso',
                    statusColor: AppColors.primary,
                  ),
                  const SizedBox(height: 12),
                  _ActivityCard(
                    title: 'Partido vs Delfines B',
                    time: '19:00-20:30',
                    status: 'Programada',
                    statusColor: AppColors.tertiary,
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                children: [
                  _ActivityListHeader(day: 'Mar', date: 'Ene 2'),
                  _ActivityCard(
                    title: 'Entrenamiento individual',
                    time: '08:00-09:00',
                    status: 'Programada',
                    statusColor: AppColors.tertiary,
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Center(
                child: TextButton(
                  onPressed: () {},
                  child: const Row(
                    children: [
                      Icon(Icons.add_circle),
                      SizedBox(width: 8),
                      Text('Nueva sesión'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _DashboardBottomNav(currentIndex: 1),
    );
  }
}

// Segment Control
class SegmentControl extends StatefulWidget {
  const SegmentControl({super.key});

  @override
  State<SegmentControl> createState() => _SegmentControlState();
}

class _SegmentControlState extends State<SegmentControl> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final labels = ['Semana', 'Mes', 'Proyectos'];
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.hairline.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: List.generate(
          labels.length,
          (index) => Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _selected = index),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selected == index
                      ? AppColors.primary
                      : Colors.transparent,
                  color: _selected == index
                      ? AppColors.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  labels[index],
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontFamily: kBodyFont,
                    color: _selected == index
                        ? AppColors.primary
                        : AppColors.inkSoft,
                    fontWeight: _selected == index
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Activity List Header
class _ActivityListHeader extends StatelessWidget {
  const _ActivityListHeader({required this.day, required this.date});

  final String day;
  final String date;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.tertiary,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            date.substring(0, 3),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontFamily: kBodyFont,
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              day,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontFamily: kBodyFont,
                color: AppColors.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              '2 actividades',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFamily: kBodyFont,
                color: AppColors.inkSoft,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// Activity Card
class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.title,
    required this.time,
    required this.status,
    required this.statusColor,
  });

  final String title;
  final String time;
  final String status;
  final Color statusColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            alignment: Alignment.center,
            child: Column(
              children: [
                Text(
                  time.substring(0, 5),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontFamily: kBodyFont,
                    color: AppColors.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  time.substring(6),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontFamily: kBodyFont,
                    color: AppColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontFamily: kBodyFont,
                    color: AppColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title.startsWith('Partido')
                      ? 'vs Delfines B'
                      : 'Cancha Principal',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontFamily: kBodyFont,
                    color: AppColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              status,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontFamily: kBodyFont,
                color: statusColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Dashboard Bottom Navigation
class _DashboardBottomNav extends StatelessWidget {
  const _DashboardBottomNav({required this.currentIndex});

  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      selectedIndex: currentIndex,
      onDestinationSelected: (index) {
        // Navegación a otras pestañas se maneja en HomeScreen
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Inicio',
        ),
        NavigationDestination(
          icon: Icon(Icons.calendar_month_outlined),
          selectedIcon: Icon(Icons.calendar_month),
          label: 'Agenda',
        ),
        NavigationDestination(
          icon: Icon(Icons.insights_outlined),
          selectedIcon: Icon(Icons.insights),
          label: 'Progreso',
        ),
        NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          selectedIcon: Icon(Icons.receipt_long),
          label: 'Cuotas',
        ),
      ],
    );
  }
}
