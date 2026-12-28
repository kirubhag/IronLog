//
//  Item.swift
//  IronLog
//
//  Created by Kirubhakaran Ganesan on 28/12/26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
