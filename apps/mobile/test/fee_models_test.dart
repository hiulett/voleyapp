import 'package:flutter_test/flutter_test.dart';
import 'package:voley_app/core/models/fee_models.dart';

void main() {
  test('FeeSummaryItem: etiquetas, estado y avance de la meta', () {
    final fee = FeeSummaryItem.fromJson({
      'id': 'f1',
      'teamId': 't1',
      'name': 'Balón Sub-13',
      'purpose': 'Comprar balones',
      'amount': 5,
      'frequency': 'Weekly',
      'startsOn': '2026-12-14',
      'status': 'Active',
      'deliveryMethod': 'Lottery',
      'ballPrice': 12.5,
      'ruleVersion': 2,
      'participantsActive': 2,
      'participantsPending': 1,
      'potBalance': 15,
      'collected': 65,
      'spent': 50,
      'rulesText': 'Aporte semanal',
      'goalAmount': 100,
      'goalDescription': 'Fondo para balones',
    });

    expect(fee.statusLabel, 'Activa');
    expect(fee.frequencyLabel, 'Semanal');
    expect(fee.methodLabel, 'Sorteo');
    expect(fee.isActive, isTrue);
    expect(fee.isDraft, isFalse);
    expect(fee.goalProgressPct, closeTo(65, 0.001));

    final capped = FeeSummaryItem.fromJson({
      'id': 'f2',
      'name': 'X',
      'purpose': 'Y',
      'amount': 1,
      'frequency': 'Unique',
      'startsOn': '2026-12-01',
      'status': 'Draft',
      'deliveryMethod': 'Manual',
      'ruleVersion': 1,
      'participantsActive': 0,
      'participantsPending': 0,
      'potBalance': 0,
      'collected': 150,
      'spent': 0,
      'rulesText': 'r',
      'goalAmount': 100,
    });
    expect(capped.goalProgressPct, 100);
    expect(capped.statusLabel, 'Borrador');

    final noGoal = FeeSummaryItem.fromJson({
      'id': 'f3',
      'name': 'X',
      'purpose': 'Y',
      'amount': 1,
      'frequency': 'Unique',
      'startsOn': '2026-12-01',
      'status': 'Closed',
      'deliveryMethod': 'Manual',
      'ruleVersion': 1,
      'participantsActive': 0,
      'participantsPending': 0,
      'potBalance': 0,
      'collected': 10,
      'spent': 10,
      'rulesText': 'r',
      'goalAmount': null,
    });
    expect(noGoal.goalProgressPct, isNull);
    expect(noGoal.statusLabel, 'Cerrada');
  });

  test(
    'FeeDetailData: participantes, cuentas con cargos derivados y pagos con reversa',
    () {
      final detail = FeeDetailData.fromJson({
        'fee': {
          'id': 'f1',
          'name': 'Balón',
          'purpose': 'Comprar balones',
          'amount': 5,
          'frequency': 'Weekly',
          'startsOn': '2026-12-14',
          'status': 'Active',
          'deliveryMethod': 'Lottery',
          'ruleVersion': 1,
          'participantsActive': 1,
          'participantsPending': 0,
          'potBalance': 15,
          'collected': 15,
          'spent': 0,
          'rulesText': 'r',
        },
        'participants': [
          {
            'id': 'p1',
            'playerId': 'pl1',
            'playerName': 'Ana',
            'status': 'Active',
            'startMode': 'FromJoin',
            'joinedOn': '2026-12-14',
            'rulesAccepted': true,
          },
        ],
        'accounts': [
          {
            'participantId': 'p1',
            'playerId': 'pl1',
            'playerName': 'Ana',
            'participantStatus': 'Active',
            'rulesAccepted': true,
            'startMode': 'FromJoin',
            'outstanding': 15,
            'creditBalance': 5,
            'totalPaid': 20,
            'charges': [
              {
                'chargeId': 'c1',
                'periodKey': '2026-W51',
                'periodStart': '2026-12-14',
                'dueDate': '2026-12-14',
                'amount': 5,
                'exemptApplied': 0,
                'paidApplied': 5,
                'outstanding': 0,
                'status': 'Paid',
              },
              {
                'chargeId': 'c2',
                'periodKey': '2026-W52',
                'periodStart': '2026-12-21',
                'dueDate': '2026-12-21',
                'amount': 5,
                'exemptApplied': 0,
                'paidApplied': 0,
                'outstanding': 5,
                'status': 'Overdue',
              },
              {
                'chargeId': 'c3',
                'periodKey': '2026-W53',
                'periodStart': '2026-12-28',
                'dueDate': '2026-12-28',
                'amount': 5,
                'exemptApplied': 5,
                'paidApplied': 0,
                'outstanding': 0,
                'status': 'Exempted',
              },
            ],
          },
        ],
        'payments': [
          {
            'id': 'pay1',
            'feeId': 'f1',
            'playerId': 'pl1',
            'amount': 20,
            'paidOn': '2026-12-20',
            'method': 'cash',
            'reference': 'R1',
            'reversed': true,
            'createdAt': '2026-12-20T10:00:00Z',
          },
          {
            'id': 'pay2',
            'feeId': 'f1',
            'playerId': 'pl1',
            'amount': 10,
            'paidOn': '2026-12-20',
            'method': 'transfer',
            'reference': 'T1',
            'reversed': false,
            'correctsPaymentId': 'pay1',
            'createdAt': '2026-12-20T10:05:00Z',
          },
        ],
      });

      expect(detail.participants.single.statusLabel, 'Activa');
      final account = detail.accounts.single;
      expect(account.outstanding, 15);
      expect(account.creditBalance, 5);
      expect(account.charges.map((c) => c.statusLabel).toList(), [
        'Pagado',
        'Atrasado',
        'Exonerado',
      ]);
      expect(detail.payments.length, 2);
      expect(detail.payments.first.reversed, isTrue);
      expect(detail.payments.last.correctsPaymentId, 'pay1');
      expect(detail.payments.last.methodLabel, 'Transferencia');
    },
  );

  test('MyFeeData: avance de meta, mis pagos y mis entregas por confirmar', () {
    final my = MyFeeData.fromJson({
      'feeId': 'f1',
      'name': 'Balón',
      'purpose': 'Comprar balones',
      'status': 'Active',
      'amount': 5,
      'frequency': 'Weekly',
      'startsOn': '2026-12-14',
      'goalAmount': 100,
      'goalDescription': 'Fondo',
      'collected': 65,
      'goalProgressPct': 65,
      'rulesText': 'Aporte semanal',
      'ruleVersion': 2,
      'deliveryMethod': 'Manual',
      'ballPrice': 12.5,
      'myParticipations': [
        {
          'participantId': 'p1',
          'playerId': 'pl1',
          'playerName': 'Ana',
          'status': 'Active',
          'startMode': 'FromJoin',
          'joinedOn': '2026-12-14',
          'rulesAccepted': true,
          'acceptedRuleVersion': 1,
          'outstanding': 0,
          'totalPaid': 10,
          'charges': [
            {
              'chargeId': 'c1',
              'periodKey': 'once',
              'periodStart': '2026-12-14',
              'dueDate': '2026-12-14',
              'amount': 10,
              'exemptApplied': 0,
              'paidApplied': 10,
              'outstanding': 0,
              'status': 'Paid',
            },
          ],
          'payments': [
            {
              'id': 'pay1',
              'feeId': 'f1',
              'playerId': 'pl1',
              'amount': 10,
              'paidOn': '2026-12-20',
              'method': 'yappy',
              'reversed': false,
            },
          ],
          'deliveries': [
            {
              'id': 'd1',
              'feeId': 'f1',
              'playerId': 'pl1',
              'playerName': 'Ana',
              'roundNo': 1,
              'unitCost': 12.5,
              'deliveredOn': '2026-12-29',
              'guardianConfirmed': false,
            },
          ],
        },
      ],
    });

    expect(my.goalProgressPct, 65);
    expect(my.ruleVersion, 2);
    expect(my.rulesText, isNotEmpty);
    final participation = my.myParticipations.single;
    expect(participation.payments.single.methodLabel, 'Yappy');
    expect(participation.deliveries.single.guardianConfirmed, isFalse);
    expect(participation.deliveries.single.roundNo, 1);
    expect(participation.charges.single.statusLabel, 'Pagado');
  });

  test('formatBalboa y catálogo de etiquetas', () {
    expect(formatBalboa(12.5), 'B/. 12.50');
    expect(formatBalboa(0), 'B/. 0.00');
    expect(formatBalboa(null), '—');
    expect(chargeStatusLabels['Pending'], 'Pendiente');
    expect(chargeStatusLabels['Overdue'], 'Atrasado');
    expect(participantStatusLabels['PendingAcceptance'], 'Reglas pendientes');
    expect(deliveryMethodLabels['AttendancePaid'], 'Asistencia y pago');
    expect(withdrawalDecisionLabels['KeepForTeam'], 'Dejar para el equipo');
  });

  test('FeeDeliveriesData: entregas y sorteos con orden', () {
    final data = FeeDeliveriesData.fromJson({
      'deliveries': [
        {
          'id': 'd1',
          'feeId': 'f1',
          'playerId': 'pl1',
          'playerName': 'Ana',
          'roundNo': 1,
          'unitCost': 12.5,
          'deliveredOn': '2026-12-29',
          'guardianConfirmed': true,
          'guardianConfirmedAt': '2026-12-29T18:00:00Z',
        },
      ],
      'potBalance': 2.5,
      'draws': [
        {
          'roundNo': 1,
          'seed': 'abcd1234',
          'algorithm': 'fisher-yates-sha256',
          'drawnAt': '2026-12-29T10:00:00Z',
          'order': ['pl2', 'pl1'],
        },
      ],
    });

    expect(data.potBalance, 2.5);
    expect(data.deliveries.single.guardianConfirmed, isTrue);
    expect(data.draws.single.order, ['pl2', 'pl1']);
    expect(data.draws.single.algorithm, 'fisher-yates-sha256');
  });
}
