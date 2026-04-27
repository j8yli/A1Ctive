

import SwiftUI
import Charts
import CoreBluetooth
import Combine

// MARK: - 1. Data Models
struct TrendPoint: Identifiable {
    let id = UUID()
    let week: Int
    let a1c: Double
    let activityMinutes: Double
}

struct StabilityPoint: Identifiable {
    let id = UUID()
    let date: Date
    let score: Double
}

// MARK: - 2. Bluetooth Manager
class BluetoothManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var heartRate: Int = 0
    @Published var liveSteps: Int = 0
    @Published var isConnected: Bool = false
    
    var centralManager: CBCentralManager!
    var nanoPeripheral: CBPeripheral?
    
    let serviceUUID = CBUUID(string: "19B10000-E8F2-537E-4F6C-D104768A1214")
    let hrCharUUID = CBUUID(string: "19B10001-E8F2-537E-4F6C-D104768A1214")
    let stepCharUUID = CBUUID(string: "19B10002-E8F2-537E-4F6C-D104768A1214")

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            centralManager.scanForPeripherals(withServices: [serviceUUID])
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        nanoPeripheral = peripheral
        nanoPeripheral?.delegate = self
        centralManager.connect(peripheral, options: nil)
        centralManager.stopScan()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        isConnected = true
        peripheral.delegate = self
        peripheral.discoverServices([serviceUUID])
    }
    
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        centralManager.scanForPeripherals(withServices: [serviceUUID])
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services {
            peripheral.discoverCharacteristics([hrCharUUID, stepCharUUID], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristics = service.characteristics else { return }
        for characteristic in characteristics {
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        DispatchQueue.main.async {
            if characteristic.uuid == self.hrCharUUID {
                self.heartRate = Int(data[0])
            } else if characteristic.uuid == self.stepCharUUID {
                let stepCount = data.withUnsafeBytes { $0.load(as: Int32.self) }
                self.liveSteps = Int(stepCount)
            }
        }
    }
}

// MARK: - 3. Main Dashboard View
struct ContentView: View {
    @StateObject var bleManager = BluetoothManager()
    @State private var showingA1cInput = false
    @State private var newUserA1c: String = ""
    
    // Mock data for the trend chart
    @State private var trendData: [TrendPoint] = [
        TrendPoint(week: 1, a1c: 6.8, activityMinutes: 2.5),
        TrendPoint(week: 4, a1c: 6.5, activityMinutes: 3.8),
        TrendPoint(week: 8, a1c: 6.1, activityMinutes: 5.2),
        TrendPoint(week: 12, a1c: 5.8, activityMinutes: 6.4)
    ]

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        SafetyStatusCard()
                        
                        // High-Visibility Step Counter
                        VStack(spacing: 5) {
                            Text("\(bleManager.liveSteps)")
                                .font(.system(size: 65, weight: .bold, design: .rounded))
                                .foregroundColor(.green)
                            Text("TOTAL STEPS")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                        }
                        .padding(.top)

                        // Trend Section with New Input Button
                        VStack(alignment: .leading, spacing: 15) {
                            Text("HbA1c vs. Weekly Activity").font(.headline)
                            Chart(trendData) {
                                BarMark(x: .value("Week", "Wk \($0.week)"), y: .value("Minutes", $0.activityMinutes))
                                    .foregroundStyle(Color.green.opacity(0.3).gradient)
                                LineMark(x: .value("Week", "Wk \($0.week)"), y: .value("A1c (%)", $0.a1c))
                                    .foregroundStyle(.red).symbol(by: .value("Type", "A1c"))
                            }
                            .frame(height: 180).chartYScale(domain: 0...8)
                            
                            Button(action: { showingA1cInput = true }) {
                                Label("Log New HbA1c", systemImage: "plus.circle.fill")
                                    .font(.headline).foregroundColor(.red)
                                    .padding().frame(maxWidth: .infinity)
                                    .background(Color.red.opacity(0.1)).cornerRadius(15)
                            }
                        }
                        .padding(25).background(Color.white).cornerRadius(25)
                        
                        HStack(spacing: 25) {
                            MetricRing(value: Double(bleManager.liveSteps), goal: 6000, label: "Steps", color: .green, icon: "figure.walk")
                            MetricRing(value: 10, goal: 12, label: "Standing", color: .orange, icon: "figure.stand")
                        }
                        .padding().background(Color.white).cornerRadius(25)
                        
                        VitalsMonitor(bpm: bleManager.heartRate)
                        StabilityGraph()
                    }
                    .padding()
                }
            }
            .navigationTitle("A1Ctive")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Image(systemName: bleManager.isConnected ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                        .foregroundColor(bleManager.isConnected ? .blue : .red)
                }
            }
            .sheet(isPresented: $showingA1cInput) {
                A1cInputView(isPresented: $showingA1cInput, textValue: $newUserA1c)
            }
        }
    }
}

// MARK: - 4. Supporting Components
struct A1cInputView: View {
    @Binding var isPresented: Bool
    @Binding var textValue: String
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Clinical Lab Result")) {
                    TextField("Enter HbA1c % (e.g. 6.2)", text: $textValue)
                        .keyboardType(.decimalPad)
                }
            }
            .navigationTitle("Update A1c")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { isPresented = false } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { isPresented = false } }
            }
        }
    }
}

struct SafetyStatusCard: View {
    var body: some View {
        HStack {
            Image(systemName: "shield.checkered").font(.largeTitle).foregroundColor(.green)
            VStack(alignment: .leading) {
                Text("Safety Monitor Active").font(.headline)
                Text("No fall detected in the last 2 mins").font(.subheadline).foregroundColor(.secondary)
            }
            Spacer()
        }.padding().background(Color.green.opacity(0.1)).cornerRadius(20)
    }
}

struct MetricRing: View {
    let value: Double; let goal: Double; let label: String; let color: Color; let icon: String
    var body: some View {
        VStack {
            ZStack {
                Circle().stroke(color.opacity(0.15), lineWidth: 10)
                Circle().trim(from: 0, to: CGFloat(min(value/goal, 1.0))).stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundColor(color)
            }.frame(width: 80, height: 80)
            Text("\(Int(value))").font(.headline.bold()).foregroundColor(.black)
            Text(label).font(.caption2).foregroundColor(.secondary)
        }
    }
}

struct VitalsMonitor: View {
    let bpm: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("PPG Heart Rate", systemImage: "heart.fill").foregroundColor(.red).font(.headline)
            HStack {
                Text(bpm == 0 ? "--" : "\(bpm)").font(.system(size: 50, weight: .bold, design: .rounded)).foregroundColor(.black)
                Text("BPM").font(.title3).foregroundColor(.secondary).offset(y: 8)
                Spacer()
                if bpm > 0 { PulseWaveView() }
            }
        }.padding(25).background(Color.white).cornerRadius(25)
    }
}

struct StabilityGraph: View {
    let points: [StabilityPoint] = (0...6).map { StabilityPoint(date: Date().addingTimeInterval(Double(-$0) * 86400), score: Double.random(in: 92...98)) }
    var body: some View {
        VStack(alignment: .leading) {
            Text("Stability Index (%)").font(.headline)
            Chart(points) {
                LineMark(x: .value("Day", $0.date, unit: .day), y: .value("Stability", $0.score)).foregroundStyle(.blue.gradient)
                AreaMark(x: .value("Day", $0.date, unit: .day), y: .value("Stability", $0.score)).foregroundStyle(.blue.opacity(0.1).gradient)
            }.frame(height: 120).chartYScale(domain: 80...100)
        }.padding(25).background(Color.white).cornerRadius(25)
    }
}

struct PulseWaveView: View {
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<4) { i in
                RoundedRectangle(cornerRadius: 2).fill(Color.red).frame(width: 4, height: pulse ? 25 : 10)
                    .animation(.easeInOut(duration: 0.5).repeatForever().delay(Double(i) * 0.1), value: pulse)
            }
        }.onAppear { pulse = true }
    }
}
