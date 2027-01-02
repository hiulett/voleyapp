// Dashboard tab screen - Inicio
// Diseño: DESIGN_DASHBOARD.md
// Theme: VoleyApp Cancha (Signal Burnt Orange #C2410C, Paper #F7F5F0, Navy Ink #101B2D)

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/models.dart';
import '../../../core/sync/sync_controller.dart';
import '../../../app/theme.dart';
import '../../court/presentation/attendance_hub_screen.dart';
import '../../planning/presentation/planning_hub_screen.dart';
import '../../progress/presentation/progress_hub_screen.dart';
import '../../fees/presentation/fees_hub_screen.dart';

/// Pestaña de Inicio: Dashboard principal con próximas actividades y acciones rápidas.
class DashboardHomeScreen extends ConsumerWidget {
  const DashboardHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncControllerProvider);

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
                    'Início',
                    style: Theme.of(context).textTheme.displaySm?.copyWith(
                      fontFamily: kHeadlineFont,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Academia Delfines',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontFamily: kBodyFont,
                      color: AppColors.inkSoft,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Hero Card - Próxima Actividad
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: _HeroCard(),
            ),
          ),

          // Acciones Rápidas
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Text(
                'Acciones rápidas',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontFamily: kBodyFont,
                  color: AppColors.inkSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Row(
                children: [
                  Expanded(
                    child: _QuickActionCard(
                      icon: Icons.add_circle_outline,
                      label: 'Nueva sesión',
                      color: AppColors.primary,
                      onPressed: () => _navigateToScreen(
                        context,
                        const AttendanceHubScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _QuickActionCard(
                      icon: Icons.group_outlined,
                      label: 'Nuevo partido',
                      color: AppColors.primary,
                      outline: true,
                      onPressed: () =>
                          _navigateToScreen(context, PlanningHubScreen()),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _QuickActionCard(
                      icon: Icons.menu_book_outlined,
                      label: 'Biblioteca',
                      color: AppColors.primary,
                      outline: true,
                      onPressed: () =>
                          _navigateToScreen(context, PlanningHubScreen()),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Tarjeta de Hoy
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Hoy',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontFamily: kBodyFont,
                      color: AppColors.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        _navigateToScreen(context, const PlanningHubScreen()),
                    child: const Text('Ver agenda'),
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
                  _ActivityCard(
                    title: 'Práctica',
                    time: '17:00-18:30',
                    status: 'En curso',
                    statusColor: AppColors.primary,
                  ),
                  const SizedBox(height: 8),
                  _ActivityCard(
                    title: 'Partido vs Delfines B',
                    time: '19:00-20:30',
                    status: 'Programada',
                    statusColor: AppColors.tertiary,
                  ),
                  const SizedBox(height: 8),
                  _ActivityCard(
                    title: 'Entrenamiento individual',
                    time: '08:00-09:00',
                    status: 'Finalizada',
                    statusColor: AppColors.inkSoft,
                  ),
                ],
              ),
            ),
          ),

          // Equipos
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Equipos',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontFamily: kBodyFont,
                      color: AppColors.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Row(
                children: [
                  _TeamCard(name: 'Delfines', players: 12, selected: true),
                  const SizedBox(width: 12),
                  _TeamCard(name: 'Ballenas', players: 10, selected: false),
                  const SizedBox(width: 12),
                  _TeamCard(name: 'Tiburones', players: 8, selected: false),
                ],
              ),
            ),
          ),

          // Avisos Recientes
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Avisos',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontFamily: kBodyFont,
                      color: AppColors.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        _navigateToScreen(context, const PlanningHubScreen()),
                    child: const Text('Ver todos'),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: _NoticeCard(
                icon: Icons.check_circle,
                title: 'Asistencia confirmada',
                subtitle: 'Ana Demo presente en la sesión de hoy',
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: _NoticeCard(
                icon: Icons.emoji_events,
                title: 'Jugadora del mes',
                subtitle: 'Carla ha sido elegida Jugadora del Mes',
              ),
            ),
          ),

          // Bottom padding
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
      bottomNavigationBar: _DashboardBottomNav(currentIndex: 0),
    );
  }

  void _navigateToScreen(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }
}

// Hero Card - Próxima Actividad
class _HeroCard extends StatelessWidget {
  const _HeroCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primaryContainer, AppColors.canvas],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Práctica hoy',
            style: Theme.of(context).textTheme.headlineSm?.copyWith(
              fontFamily: kHeadlineFont,
              color: AppColors.inkOnPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '17:00-18:30 | Cancha Principal',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontFamily: kBodyFont,
              color: AppColors.inkOnPrimaryContainer,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {},
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.inkOnPrimaryContainer,
                foregroundColor: AppColors.primaryContainer,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.play_arrow),
                  SizedBox(width: 8),
                  Text(
                    'Iniciar ahora',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Quick Action Card
class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.label,
    required this.color,
    this.outline = false,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool outline;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: outline ? Colors.white : color,
        foregroundColor: outline ? color : Colors.white,
        side: outline ? BorderSide(color: color, width: 1.5) : BorderSide.none,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: outline ? color : Colors.white,
            ),
          ),
        ],
      ),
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
                  time,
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

// Team Card
class _TeamCard extends StatelessWidget {
  const _TeamCard({
    required this.name,
    required this.players,
    required this.selected,
  });

  final String name;
  final int players;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 80,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: selected ? AppColors.primary : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? AppColors.primary : AppColors.hairline,
          width: 2,
        ),
      ),
      child: Column(
        children: [
          Icon(
            Icons.sports_volleyball,
            color: selected ? Colors.white : AppColors.inkSoft,
            size: 24,
          ),
          const SizedBox(height: 8),
          Text(
            name,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontFamily: kBodyFont,
              color: selected ? Colors.white : AppColors.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$players',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontFamily: kBodyFont,
              color: selected ? Colors.white : AppColors.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}

// Notice Card
class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.hairline.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: AppColors.ink),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontFamily: kBodyFont,
                    color: AppColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontFamily: kBodyFont,
                    color: AppColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: AppColors.hairline),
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
